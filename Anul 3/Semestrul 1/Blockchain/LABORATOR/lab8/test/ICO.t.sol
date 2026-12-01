// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {ICO, ICOToken} from "../src/ICO.sol";

contract ReentrantRefundInvestor {
    ICO private immutable ico;
    bool public reentryAttempted;
    bool public reentrySucceeded;

    constructor(ICO _ico) {
        ico = _ico;
    }

    function invest() external {
        ico.invest{value: 0.01 ether}();
    }

    function refund() external {
        ico.refund();
    }

    receive() external payable {
        reentryAttempted = true;
        (reentrySucceeded, ) = address(ico).call(
            abi.encodeWithSelector(ICO.refund.selector)
        );
    }
}

contract ICOTest is Test {
    ICO private ico;
    address private owner = makeAddr("owner");
    address private investor1 = makeAddr("investor1");
    address private investor2 = makeAddr("investor2");

    uint256 private startDate;
    uint256 private endDate;
    uint256 private constant UNIT_PRICE = 0.01 ether;
    uint256 private constant MIN_TOKENS = 10;

    function setUp() public {
        ico = new ICO();
        startDate = block.timestamp + 1 days;
        endDate = startDate + 1 days;

        vm.prank(owner);
        ico.initialize(startDate, endDate, UNIT_PRICE, MIN_TOKENS);

        vm.deal(investor1, 10 ether);
        vm.deal(investor2, 10 ether);
    }

    function test_SuccessfulICO_DistributesERC20Tokens() public {
        vm.warp(startDate);

        vm.prank(investor1);
        ico.invest{value: 0.05 ether}();
        vm.prank(investor2);
        ico.invest{value: 0.08 ether}();

        vm.warp(endDate);
        vm.prank(owner);
        ico.finalizeICO();

        ICOToken token = ico.token();
        assertTrue(ico.successful());
        assertEq(token.balanceOf(investor1), 5 ether);
        assertEq(token.balanceOf(investor2), 8 ether);
        assertEq(token.totalSupply(), 13 ether);
        assertEq(address(ico).balance, 0.13 ether);
    }

    function test_FailedICO_AllowsInvestorsToRefund() public {
        vm.warp(startDate);

        vm.prank(investor1);
        ico.invest{value: 0.03 ether}();
        vm.prank(investor2);
        ico.invest{value: 0.02 ether}();

        vm.warp(endDate);
        vm.prank(owner);
        ico.finalizeICO();

        assertFalse(ico.successful());
        assertEq(address(ico).balance, 0.05 ether);

        vm.prank(investor1);
        ico.refund();
        vm.prank(investor2);
        ico.refund();

        assertEq(investor1.balance, 10 ether);
        assertEq(investor2.balance, 10 ether);
        assertEq(address(ico).balance, 0);
        assertEq(ico.investments(investor1), 0);
        assertEq(ico.investments(investor2), 0);
    }

    function test_InitializeCanOnlyBeCalledOnce() public {
        vm.prank(investor1);
        vm.expectRevert(bytes("Already initialized"));
        ico.initialize(startDate, endDate, UNIT_PRICE, MIN_TOKENS);

        assertEq(ico.owner(), owner);
    }

    function test_InvestRejectsFractionalTokenAmounts() public {
        vm.warp(startDate);

        vm.prank(investor1);
        vm.expectRevert(bytes("Investment must buy whole tokens"));
        ico.invest{value: UNIT_PRICE + 1}();
    }

    function test_NonOwnerCannotFinalize() public {
        vm.warp(endDate);

        vm.prank(investor1);
        vm.expectRevert(bytes("Only owner"));
        ico.finalizeICO();
    }

    function test_RefundCannotBeReentered() public {
        ReentrantRefundInvestor attacker = new ReentrantRefundInvestor(ico);
        vm.deal(address(attacker), 1 ether);
        vm.warp(startDate);

        attacker.invest();

        vm.warp(endDate);
        vm.prank(owner);
        ico.finalizeICO();

        attacker.refund();

        assertTrue(attacker.reentryAttempted());
        assertFalse(attacker.reentrySucceeded());
        assertEq(address(attacker).balance, 1 ether);
        assertEq(ico.investments(address(attacker)), 0);
    }
}
