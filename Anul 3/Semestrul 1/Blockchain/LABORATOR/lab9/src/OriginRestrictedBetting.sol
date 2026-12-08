// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {PrevrandaoBetting} from "./PrevrandaoBetting.sol";

/// @notice Restrictie demonstrativa care respinge apelurile prin alte contracte
contract OriginRestrictedBetting is PrevrandaoBetting {
    constructor(address feed, uint256 ticketPriceUsd_, uint256 roundDuration_)
        PrevrandaoBetting(feed, ticketPriceUsd_, roundDuration_)
    {}

    function drawWinner() public override {
        require(msg.sender == tx.origin);
        super.drawWinner();
    }
}
