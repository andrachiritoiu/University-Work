// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {PriceConverter} from "./PriceConverter.sol";

/// @notice Pool de pariuri heads/tails cu mize USD, Chainlink VRF si retrageri individuale
contract CoinTossBetting is VRFConsumerBaseV2Plus {
    using PriceConverter for AggregatorV3Interface;

    enum Side {
        Heads,
        Tails
    }

    enum State {
        Open,
        Drawing
    }

    struct Settlement {
        bool settled;
        Side result;
        uint256 winningUsd;
        uint256 payoutWei;
        uint256 winnerCount;
        uint256 claimedCount;
        uint256 claimedWei;
    }

    uint256 public constant MIN_BET_USD = 5e18;
    uint256 public constant MAX_BET_USD = 100e18;
    uint256 public constant MAX_PRICE_DELAY = 3 hours;
    uint256 public constant OWNER_FEE_BPS = 200;
    uint256 public constant BASIS_POINTS = 10_000;

    uint16 public constant REQUEST_CONFIRMATIONS = 3;
    uint32 public constant NUM_WORDS = 1;
    uint32 public constant CALLBACK_GAS_LIMIT = 500_000;

    AggregatorV3Interface public immutable priceFeed;
    bytes32 public immutable keyHash;
    uint256 public immutable subscriptionId;
    uint256 public immutable roundDuration;

    State public state;
    uint256 public round = 1;
    uint256 public roundEnd;
    uint256 public lastRequestId;
    uint256 public roundWagerWei;
    uint256 public carryoverWei;
    uint256 public pendingWinningsWei;
    uint256 public totalRefunds;
    uint256 public ownerFees;

    Side public lastResult;

    mapping(address => uint256) public refunds;
    mapping(uint256 => mapping(Side => uint256)) public totalWagerUsd;
    mapping(uint256 => mapping(Side => uint256)) public participantCount;
    mapping(uint256 => mapping(address => mapping(Side => uint256))) public userWagerUsd;
    mapping(uint256 => Settlement) public settlements;
    mapping(uint256 => mapping(address => bool)) public winningsClaimed;

    event BetPlaced(uint256 indexed round, address indexed player, Side side, uint256 amountUsd, uint256 paidWei);
    event DrawRequested(uint256 indexed round, uint256 indexed requestId);
    event RoundSettled(uint256 indexed round, Side result, uint256 feeWei, uint256 distributableWei);
    event WinningsClaimed(uint256 indexed round, address indexed player, uint256 amountWei);
    event RefundClaimed(address indexed player, uint256 amountWei);
    event OwnerFeeClaimed(address indexed owner, uint256 amountWei);
    event RoundRestarted(uint256 indexed round, uint256 roundEnd);

    error InvalidAddress();
    error InvalidBetAmount(uint256 amountUsd);
    error NotEnoughEth(uint256 sent, uint256 required);
    error RoundClosed(uint256 roundEnd);
    error DrawInProgress();
    error RoundNotFinished(uint256 roundEnd);
    error NothingToClaim();
    error AlreadyClaimed();
    error NothingToWithdraw();
    error NotOwner();
    error TransferFailed();

    constructor(
        address feed,
        uint256 roundDuration_,
        address vrfCoordinator,
        bytes32 keyHash_,
        uint256 subscriptionId_
    ) VRFConsumerBaseV2Plus(vrfCoordinator) {
        if (feed == address(0) || vrfCoordinator == address(0)) revert InvalidAddress();
        priceFeed = AggregatorV3Interface(feed);
        roundDuration = roundDuration_;
        roundEnd = block.timestamp + roundDuration_;
        keyHash = keyHash_;
        subscriptionId = subscriptionId_;
    }

    function quoteBetWei(uint256 amountUsd) public view returns (uint256) {
        return priceFeed.usdToWei(MAX_PRICE_DELAY, amountUsd);
    }

    function currentPoolWei() external view returns (uint256) {
        return carryoverWei + roundWagerWei;
    }

    function totalOwed() public view returns (uint256) {
        return roundWagerWei + carryoverWei + pendingWinningsWei + totalRefunds + ownerFees;
    }

    //4.1 Verifica limitele USD si inregistreaza miza pentru una dintre cele doua fete
    function placeBet(Side side, uint256 amountUsd) external payable {
        if (state != State.Open) revert DrawInProgress();
        if (block.timestamp >= roundEnd) revert RoundClosed(roundEnd);
        if (amountUsd < MIN_BET_USD || amountUsd > MAX_BET_USD) revert InvalidBetAmount(amountUsd);

        uint256 requiredWei = quoteBetWei(amountUsd);
        if (msg.value < requiredWei) revert NotEnoughEth(msg.value, requiredWei);

        uint256 previousSideWager = userWagerUsd[round][msg.sender][side];
        if (previousSideWager == 0) participantCount[round][side] += 1;
        userWagerUsd[round][msg.sender][side] = previousSideWager + amountUsd;
        totalWagerUsd[round][side] += amountUsd;

        roundWagerWei += requiredWei;
        uint256 refund = msg.value - requiredWei;
        refunds[msg.sender] += refund;
        totalRefunds += refund;

        emit BetPlaced(round, msg.sender, side, amountUsd, requiredWei);
    }

    function drawWinner() external {
        if (state != State.Open) revert DrawInProgress();
        if (block.timestamp < roundEnd) revert RoundNotFinished(roundEnd);
        if (roundWagerWei == 0) {
            roundEnd = block.timestamp + roundDuration;
            emit RoundRestarted(round, roundEnd);
            return;
        }

        state = State.Drawing;
        uint256 requestId = s_vrfCoordinator.requestRandomWords(
            VRFV2PlusClient.RandomWordsRequest({
                keyHash: keyHash,
                subId: subscriptionId,
                requestConfirmations: REQUEST_CONFIRMATIONS,
                callbackGasLimit: CALLBACK_GAS_LIMIT,
                numWords: NUM_WORDS,
                extraArgs: VRFV2PlusClient._argsToBytes(VRFV2PlusClient.ExtraArgsV1({nativePayment: false}))
            })
        );
        lastRequestId = requestId;
        emit DrawRequested(round, requestId);
    }

    //4.3 Castigatorii isi retrag separat cota acumulata pentru runda
    function claimWinnings(uint256 settledRound) external {
        Settlement storage settlement = settlements[settledRound];
        if (!settlement.settled) revert NothingToClaim();
        if (winningsClaimed[settledRound][msg.sender]) revert AlreadyClaimed();

        uint256 winningUsd = userWagerUsd[settledRound][msg.sender][settlement.result];
        if (winningUsd == 0) revert NothingToClaim();

        winningsClaimed[settledRound][msg.sender] = true;
        uint256 amount = settlement.payoutWei * winningUsd / settlement.winningUsd;
        settlement.claimedCount += 1;
        settlement.claimedWei += amount;
        pendingWinningsWei -= amount;

        if (settlement.claimedCount == settlement.winnerCount) {
            uint256 roundingDust = settlement.payoutWei - settlement.claimedWei;
            pendingWinningsWei -= roundingDust;
            carryoverWei += roundingDust;
        }

        if (amount != 0) _send(msg.sender, amount);
        emit WinningsClaimed(settledRound, msg.sender, amount);
    }

    //4.3 Rambursarile si comisionul proprietarului folosesc acelasi model de retragere
    function claimRefund() external {
        uint256 amount = refunds[msg.sender];
        if (amount == 0) revert NothingToWithdraw();

        refunds[msg.sender] = 0;
        totalRefunds -= amount;
        _send(msg.sender, amount);
        emit RefundClaimed(msg.sender, amount);
    }

    function claimOwnerFees() external {
        if (msg.sender != owner()) revert NotOwner();
        uint256 amount = ownerFees;
        if (amount == 0) revert NothingToWithdraw();

        ownerFees = 0;
        _send(owner(), amount);
        emit OwnerFeeClaimed(owner(), amount);
    }

    function fulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) internal override {
        if (requestId != lastRequestId || state != State.Drawing) return;
        Side result = randomWords[0] % 2 == 0 ? Side.Heads : Side.Tails;
        _settle(result);
    }

    function _settle(Side result) private {
        uint256 settledRound = round;
        uint256 totalPot = carryoverWei + roundWagerWei;
        //4.2 Comisionul se aplica mizelor noi, iar potul fara castigatori se reporteaza net
        uint256 fee = roundWagerWei * OWNER_FEE_BPS / BASIS_POINTS;
        uint256 distributable = totalPot - fee;
        uint256 winningUsd = totalWagerUsd[settledRound][result];

        ownerFees += fee;
        Settlement storage settlement = settlements[settledRound];
        settlement.settled = true;
        settlement.result = result;
        settlement.winningUsd = winningUsd;
        settlement.winnerCount = participantCount[settledRound][result];

        if (winningUsd == 0) {
            carryoverWei = distributable;
        } else {
            carryoverWei = 0;
            settlement.payoutWei = distributable;
            pendingWinningsWei += distributable;
        }

        lastResult = result;
        roundWagerWei = 0;
        round += 1;
        roundEnd = block.timestamp + roundDuration;
        state = State.Open;
        emit RoundSettled(settledRound, result, fee, distributable);
    }

    function _send(address recipient, uint256 amount) private {
        (bool success,) = recipient.call{value: amount}("");
        if (!success) revert TransferFailed();
    }
}
