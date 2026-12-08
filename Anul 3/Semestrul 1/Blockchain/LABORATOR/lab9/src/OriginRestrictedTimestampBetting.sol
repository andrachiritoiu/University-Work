// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {TimestampBetting} from "./TimestampBetting.sol";

contract OriginRestrictedTimestampBetting is TimestampBetting {
    constructor(address feed, uint256 ticketPriceUsd_, uint256 roundDuration_)
        TimestampBetting(feed, ticketPriceUsd_, roundDuration_)
    {}

    function drawWinner() public override {
        require(msg.sender == tx.origin);
        super.drawWinner();
    }
}
