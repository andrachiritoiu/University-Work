// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockV3Aggregator} from "@chainlink/contracts/src/v0.8/tests/MockV3Aggregator.sol";
import {VRFCoordinatorV2_5Mock} from "@chainlink/contracts/src/v0.8/vrf/mocks/VRFCoordinatorV2_5Mock.sol";
import {CoinTossBetting} from "../src/CoinTossBetting.sol";

contract CoinTossBettingTest is Test {
    uint96 constant BASE_FEE = 0.1 ether;
    uint96 constant GAS_PRICE = 1 gwei;
    int256 constant WEI_PER_UNIT_LINK = 4e15;
    bytes32 constant KEY_HASH = bytes32(uint256(1));

    MockV3Aggregator feed;
    VRFCoordinatorV2_5Mock coordinator;
    CoinTossBetting betting;
    uint256 subId;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    address mallory = makeAddr("mallory");
    address owner = makeAddr("owner");

    function setUp() public {
        vm.warp(1_700_000_000);
        vm.roll(100);
        feed = new MockV3Aggregator(8, 2000e8);
        coordinator = new VRFCoordinatorV2_5Mock(BASE_FEE, GAS_PRICE, WEI_PER_UNIT_LINK);
        subId = coordinator.createSubscription();
        coordinator.fundSubscription(subId, 1000 ether);

        vm.prank(owner);
        betting = new CoinTossBetting(address(feed), 1 days, address(coordinator), KEY_HASH, subId);
        coordinator.addConsumer(subId, address(betting));

        vm.deal(alice, 10 ether);
        vm.deal(bob, 10 ether);
        vm.deal(carol, 10 ether);
        vm.deal(mallory, 10 ether);
    }

    function test_BetLimitsAreEnforcedInUsd() public {
        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(CoinTossBetting.InvalidBetAmount.selector, 5e18 - 1)
        );
        betting.placeBet{value: 1 ether}(CoinTossBetting.Side.Heads, 5e18 - 1);

        vm.prank(alice);
        vm.expectRevert(
            abi.encodeWithSelector(CoinTossBetting.InvalidBetAmount.selector, 100e18 + 1)
        );
        betting.placeBet{value: 1 ether}(CoinTossBetting.Side.Heads, 100e18 + 1);

        _place(alice, CoinTossBetting.Side.Heads, 5e18, 0);
        _place(bob, CoinTossBetting.Side.Tails, 100e18, 0);
        assertEq(betting.totalWagerUsd(1, CoinTossBetting.Side.Heads), 5e18);
        assertEq(betting.totalWagerUsd(1, CoinTossBetting.Side.Tails), 100e18);
    }

    function test_WinnersShareOneSideProportionally() public {
        uint256 aliceStake = 10e18;
        uint256 bobStake = 20e18;
        uint256 aliceWei = _place(alice, CoinTossBetting.Side.Heads, aliceStake, 0);
        uint256 bobWei = _place(bob, CoinTossBetting.Side.Heads, bobStake, 0);
        uint256 pot = aliceWei + bobWei;

        uint256 requestId = _draw();
        coordinator.fulfillRandomWordsWithOverride(requestId, address(betting), _words(0));

        uint256 fee = pot * 200 / 10_000;
        uint256 distributable = pot - fee;
        uint256 aliceShare = distributable * aliceStake / (aliceStake + bobStake);
        uint256 bobShare = distributable * bobStake / (aliceStake + bobStake);

        (bool settled,, uint256 winningUsd, uint256 payoutWei,,,) = betting.settlements(1);
        assertTrue(settled);
        assertEq(winningUsd, aliceStake + bobStake);
        assertEq(payoutWei, distributable);
        assertEq(betting.ownerFees(), fee);

        uint256 aliceBefore = alice.balance;
        vm.prank(alice);
        betting.claimWinnings(1);
        assertEq(alice.balance, aliceBefore + aliceShare);

        uint256 bobBefore = bob.balance;
        vm.prank(bob);
        betting.claimWinnings(1);
        assertEq(bob.balance, bobBefore + bobShare);

        uint256 ownerBefore = owner.balance;
        vm.prank(owner);
        betting.claimOwnerFees();
        assertEq(owner.balance, ownerBefore + fee);
        _assertSolvent();
    }

    function test_NoWinnerPaysFeeAndRollsOverRemainingPot() public {
        uint256 stakeWei = _place(alice, CoinTossBetting.Side.Tails, 25e18, 0);
        uint256 requestId = _draw();
        coordinator.fulfillRandomWordsWithOverride(requestId, address(betting), _words(0));

        uint256 fee = stakeWei * 200 / 10_000;
        assertEq(uint256(betting.lastResult()), uint256(CoinTossBetting.Side.Heads));
        assertEq(betting.ownerFees(), fee);
        assertEq(betting.carryoverWei(), stakeWei - fee);
        assertEq(betting.pendingWinningsWei(), 0);
        _assertSolvent();
    }

    function test_OverpaymentIsRefundableAndSolvent() public {
        uint256 amountUsd = 5e18;
        uint256 requiredWei = betting.quoteBetWei(amountUsd);
        uint256 overpayment = 0.01 ether;

        _place(alice, CoinTossBetting.Side.Heads, amountUsd, overpayment);
        assertEq(betting.refunds(alice), overpayment);
        _assertSolvent();

        uint256 before = alice.balance;
        vm.prank(alice);
        betting.claimRefund();
        assertEq(alice.balance, before + overpayment);
        assertEq(betting.currentPoolWei(), requiredWei);
        _assertSolvent();
    }

    function test_WithdrawalsPreserveBalanceLiabilityInvariant() public {
        _place(alice, CoinTossBetting.Side.Heads, 15e18, 0);
        _place(bob, CoinTossBetting.Side.Tails, 25e18, 0);
        _assertSolvent();

        uint256 requestId = _draw();
        _assertSolvent();
        coordinator.fulfillRandomWordsWithOverride(requestId, address(betting), _words(0));
        _assertSolvent();

        vm.prank(alice);
        betting.claimWinnings(1);
        _assertSolvent();

        vm.prank(owner);
        betting.claimOwnerFees();
        _assertSolvent();
    }

    function _draw() private returns (uint256 requestId) {
        vm.warp(betting.roundEnd());
        betting.drawWinner();
        requestId = betting.lastRequestId();
    }

    function _place(
        address player,
        CoinTossBetting.Side side,
        uint256 amountUsd,
        uint256 overpayment
    ) private returns (uint256 requiredWei) {
        requiredWei = betting.quoteBetWei(amountUsd);
        vm.prank(player);
        betting.placeBet{value: requiredWei + overpayment}(side, amountUsd);
        _assertSolvent();
    }

    function _words(uint256 value) private pure returns (uint256[] memory words) {
        words = new uint256[](1);
        words[0] = value;
    }

    function _assertSolvent() private view {
        assertEq(address(betting).balance, betting.totalOwed());
    }
}
