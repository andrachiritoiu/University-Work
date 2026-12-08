// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BettingBase} from "./BettingBase.sol";

/// @notice Nesigur: castigatorul este derivat din block.timestamp
/// @dev Contract demonstrativ, vulnerabil la atacurile din teste
contract TimestampBetting is BettingBase {
    constructor(address feed, uint256 ticketPriceUsd_, uint256 roundDuration_)
        BettingBase(feed, ticketPriceUsd_, roundDuration_)
    {}

    function _requestRandomness() internal override {
        // Valorile folosite sunt cunoscute inainte de tranzactie
        // In Proof-of-Stake timestamp-ul este timpul genesis plus 12 secunde per slot
        uint256 randomness =
            uint256(keccak256(abi.encodePacked(block.timestamp, playersByRound[round].length)));
        _settle(randomness);
    }
}
