// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {BettingBase} from "./BettingBase.sol";

/// @notice Castigatorul este ales cu Chainlink VRF v2.5 prin subscription
/// @dev drawWinner() trimite cererea; castigatorul este ales la apelul ulterior al coordinator-ului
contract VRFBetting is BettingBase, VRFConsumerBaseV2Plus {
    uint16 public constant REQUEST_CONFIRMATIONS = 3;
    uint32 public constant NUM_WORDS = 2;
    uint32 public constant CALLBACK_GAS_LIMIT = 30_000;
    uint32 public constant RETRY_CALLBACK_GAS_LIMIT = 500_000;
    uint256 public constant RETRY_DELAY = 24 hours;

    bytes32 public immutable keyHash; // gas lane
    uint256 public immutable subscriptionId;

    uint256 public lastRequestId;
    uint256 public lastRequestTimestamp;

    event DrawRequested(uint256 indexed round, uint256 indexed requestId);

    error NoPendingRequest();
    error RetryTooEarly(uint256 retryAt);

    constructor(
        address feed,
        uint256 ticketPriceUsd_,
        uint256 roundDuration_,
        address vrfCoordinator,
        bytes32 keyHash_,
        uint256 subscriptionId_
    ) BettingBase(feed, ticketPriceUsd_, roundDuration_) VRFConsumerBaseV2Plus(vrfCoordinator) {
        keyHash = keyHash_;
        subscriptionId = subscriptionId_;
    }

    function _requestRandomness() internal override {
        _requestRandomnessWithGasLimit(CALLBACK_GAS_LIMIT);
    }

    //3.2 Retrimite cererea doar dupa timeout, cu suficient gas pentru callback
    function retryDraw() external {
        if (state != State.Drawing) revert NoPendingRequest();
        uint256 retryAt = lastRequestTimestamp + RETRY_DELAY;
        if (block.timestamp < retryAt) revert RetryTooEarly(retryAt);

        _requestRandomnessWithGasLimit(RETRY_CALLBACK_GAS_LIMIT);
    }

    function _requestRandomnessWithGasLimit(uint32 callbackGasLimit) private {
        uint256 requestId = s_vrfCoordinator.requestRandomWords(
            VRFV2PlusClient.RandomWordsRequest({
                keyHash: keyHash,
                subId: subscriptionId,
                requestConfirmations: REQUEST_CONFIRMATIONS,
                callbackGasLimit: callbackGasLimit,
                numWords: NUM_WORDS,
                extraArgs: VRFV2PlusClient._argsToBytes(VRFV2PlusClient.ExtraArgsV1({nativePayment: true}))
            })
        );
        lastRequestId = requestId;
        lastRequestTimestamp = block.timestamp;
        emit DrawRequested(round, requestId);
    }

    /// @dev Apelata prin rawFulfillRandomWords, care verifica adresa coordinator-ului
    /// @dev Functia nu trebuie sa dea revert deoarece coordinator-ul nu reincearca callback-ul esuat
    function fulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) internal override {
        if (requestId != lastRequestId || state != State.Drawing) return;
        _settleTwo(randomWords[0], randomWords[1]);
    }
}
