// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BettingBase} from "./BettingBase.sol";

/// @notice Demonstratie: hash-ul blocului anterior este public si poate fi influentat de proposer
contract BlockhashBetting is BettingBase {
    constructor(address feed, uint256 ticketPriceUsd_, uint256 roundDuration_)
        BettingBase(feed, ticketPriceUsd_, roundDuration_)
    {}

    function _requestRandomness() internal override {
        bytes32 entropy = blockhash(block.number - 1);
        uint256 randomness = uint256(keccak256(abi.encodePacked(entropy, playersByRound[round].length)));
        _settle(randomness);
    }
}
