// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BettingBase} from "./BettingBase.sol";

/// @notice Demonstratie: block.prevrandao ofera entropie mai buna decat timestamp-ul, dar nu este VRF
contract PrevrandaoBetting is BettingBase {
    constructor(address feed, uint256 ticketPriceUsd_, uint256 roundDuration_)
        BettingBase(feed, ticketPriceUsd_, roundDuration_)
    {}

    function _requestRandomness() internal override {
        uint256 randomness =
            uint256(keccak256(abi.encodePacked(block.prevrandao, playersByRound[round].length)));
        _settle(randomness);
    }
}
