// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";
import {PriceConverter} from "./PriceConverter.sol";

/// @notice Pool de pariuri pe runde, cu bilete cotate in USD si platite in ETH
/// @dev Contractele derivate aleg sursa de aleatorietate prin _requestRandomness
/// @dev Premiul se retrage prin withdrawal pattern
abstract contract BettingBase {
    using PriceConverter for AggregatorV3Interface;

    enum State {
        Open, // tickets can be bought until roundEnd
        Drawing // the winner is being chosen; no tickets can be bought
    }

    uint256 public constant MAX_PRICE_DELAY = 3 hours;

    AggregatorV3Interface public immutable priceFeed;
    uint256 public immutable ticketPriceUsd; // 18 decimals
    uint256 public immutable roundDuration; // seconds

    State public state;
    uint256 public round;
    uint256 public roundEnd;
    uint256 public pot; // wei collected in the current round
    address public lastWinner;
    address public lastSecondWinner;
    uint256 public lastWinnerTicketIndex;
    uint256 public lastSecondWinnerTicketIndex;

    mapping(uint256 => address[]) internal playersByRound;

    mapping(address => uint256) public winnings; // prizes not yet withdrawn
    uint256 public totalOwed; // sum of winnings
    //1.1 ETH platit peste pretul biletului poate fi rambursat
    mapping(address => uint256) public refunds;

    event TicketBought(uint256 indexed round, address indexed player, uint256 paidWei, uint256 paidUsd);
    event RoundRestarted(uint256 indexed round, uint256 roundEnd);
    event WinnerSelected(uint256 indexed round, address indexed winner, uint256 prize, uint256 randomness);
    event Withdrawal(address indexed player, uint256 amount);
    event RefundClaimed(address indexed player, uint256 amount);

    error DrawInProgress();
    error RoundClosed(uint256 roundEnd);
    error RoundNotFinished(uint256 roundEnd);
    error NotEnoughEth(uint256 sent, uint256 required);
    error NothingToWithdraw();
    error NothingToRefund();
    error InvalidTicketCount();
    error TransferFailed();

    constructor(address feed, uint256 _ticketPriceUsd, uint256 _roundDuration) {
        priceFeed = AggregatorV3Interface(feed);
        ticketPriceUsd = _ticketPriceUsd;
        roundDuration = _roundDuration;
        round = 1;
        roundEnd = block.timestamp + _roundDuration;
    }

    /// @return pretul curent al unui bilet in wei
    function ticketPriceWei() public view returns (uint256) {
        return priceFeed.usdToWei(MAX_PRICE_DELAY, ticketPriceUsd);
    }

    /// @return valoarea potului curent in USD cu 18 zecimale
    function potUsd() external view returns (uint256) {
        return priceFeed.weiToUsd(MAX_PRICE_DELAY, pot);
    }

    function getPlayers() external view returns (address[] memory) {
        return playersByRound[round];
    }

    function getPlayersForRound(uint256 roundNumber) external view returns (address[] memory) {
        return playersByRound[roundNumber];
    }

    function numPlayers() external view returns (uint256) {
        return playersByRound[round].length;
    }

    /// @notice Cumpara un bilet
    function enter() public payable virtual {
        _buyTickets(1);
    }

    //1.2 Cumpara mai multe bilete intr-o tranzactie, folosind acelasi pret
    function buyTickets(uint256 count) public payable virtual {
        _buyTickets(count);
    }

    function _buyTickets(uint256 count) internal {
        if (count == 0) revert InvalidTicketCount();
        if (state != State.Open) revert DrawInProgress();
        if (block.timestamp >= roundEnd) revert RoundClosed(roundEnd);
        uint256 pricePerTicket = ticketPriceWei();
        uint256 totalRequired = pricePerTicket * count;
        if (msg.value < totalRequired) revert NotEnoughEth(msg.value, totalRequired);

        for (uint256 i; i < count; ++i) {
            playersByRound[round].push(msg.sender);
            emit TicketBought(round, msg.sender, pricePerTicket, ticketPriceUsd);
        }
        pot += totalRequired;
        //1.1 Exclude supraplata din pot si o inregistreaza pentru rambursare
        refunds[msg.sender] += msg.value - totalRequired;
    }

    //1.1 Reseteaza soldul inainte de transfer pentru a preveni retragerile repetate
    function claimRefund() external {
        uint256 amount = refunds[msg.sender];
        if (amount == 0) revert NothingToRefund();

        refunds[msg.sender] = 0;
        (bool success,) = msg.sender.call{value: amount}("");
        if (!success) revert TransferFailed();
        emit RefundClaimed(msg.sender, amount);
    }

    /// @notice Incheie runda dupa roundEnd; functia poate fi apelata de oricine
    function drawWinner() public virtual {
        if (state != State.Open) revert DrawInProgress();
        if (block.timestamp < roundEnd) revert RoundNotFinished(roundEnd);

        if (playersByRound[round].length == 0) {
            roundEnd = block.timestamp + roundDuration;
            emit RoundRestarted(round, roundEnd);
            return;
        }
        state = State.Drawing;
        _requestRandomness();
    }

    /// @notice Castigatorul isi retrage premiul folosind checks-effects-interactions
    function withdraw() external {
        uint256 amount = winnings[msg.sender];
        if (amount == 0) revert NothingToWithdraw();

        winnings[msg.sender] = 0;
        totalOwed -= amount;

        (bool success,) = msg.sender.call{value: amount}("");
        if (!success) revert TransferFailed();
        emit Withdrawal(msg.sender, amount);
    }

    /// @dev Trebuie sa conduca la _settle, imediat sau intr-o tranzactie ulterioara
    function _requestRandomness() internal virtual;

    /// @dev Alege castigatorul si porneste runda urmatoare
    function _settle(uint256 randomness) internal {
        uint256 ticketIndex = randomness % playersByRound[round].length;
        address winner = playersByRound[round][ticketIndex];
        uint256 prize = pot;

        winnings[winner] += prize;
        totalOwed += prize;
        lastWinner = winner;
        lastSecondWinner = address(0);
        lastWinnerTicketIndex = ticketIndex;
        lastSecondWinnerTicketIndex = type(uint256).max;
        emit WinnerSelected(round, winner, prize, randomness);

        _startNextRound();
    }

    /// @dev Imparte premiul 80% si 20% intre bilete diferite daca exista cel putin doua
    function _settleTwo(uint256 firstRandomness, uint256 secondRandomness) internal {
        uint256 currentRound = round;
        uint256 ticketCount = playersByRound[currentRound].length;
        uint256 firstIndex = firstRandomness % ticketCount;
        address firstWinner = playersByRound[currentRound][firstIndex];
        uint256 firstPrize;

        if (ticketCount > 1) {
            uint256 secondIndex = secondRandomness % (ticketCount - 1);
            if (secondIndex >= firstIndex) ++secondIndex;

            address secondWinner = playersByRound[currentRound][secondIndex];
            uint256 secondPrize = (pot * 20) / 100;
            firstPrize = pot - secondPrize;
            winnings[firstWinner] += firstPrize;
            winnings[secondWinner] += secondPrize;
            totalOwed += pot;
            lastSecondWinner = secondWinner;
            lastSecondWinnerTicketIndex = secondIndex;
            emit WinnerSelected(currentRound, secondWinner, secondPrize, secondRandomness);
        } else {
            firstPrize = pot;
            winnings[firstWinner] += firstPrize;
            totalOwed += pot;
            lastSecondWinner = address(0);
            lastSecondWinnerTicketIndex = type(uint256).max;
        }

        lastWinner = firstWinner;
        lastWinnerTicketIndex = firstIndex;
        emit WinnerSelected(currentRound, firstWinner, firstPrize, firstRandomness);
        _startNextRound();
    }

    function _startNextRound() private {
        pot = 0;
        round += 1;
        roundEnd = block.timestamp + roundDuration;
        state = State.Open;
    }
}
