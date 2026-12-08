// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockV3Aggregator} from "@chainlink/contracts/src/v0.8/tests/MockV3Aggregator.sol";
import {BettingBase} from "../src/BettingBase.sol";
import {TimestampBetting} from "../src/TimestampBetting.sol";
import {PriceConverter} from "../src/PriceConverter.sol";

contract PriceFeedTest is Test {
    MockV3Aggregator feed;
    TimestampBetting betting;
    address alice = makeAddr("alice");

    uint8 constant DECIMALS = 8;
    int256 constant ETH_USD = 2000e8; // 1 ETH = 2,000 USD
    uint256 constant TICKET_USD = 10e18; // 10 USD

    function setUp() public {
        vm.warp(1_700_000_000);
        feed = new MockV3Aggregator(DECIMALS, ETH_USD);
        betting = new TimestampBetting(address(feed), TICKET_USD, 1 days);
        vm.deal(alice, 10 ether);
    }

    function test_TicketPriceInWei() public view {
        // 10 USD impartit la 2000 USD per ETH inseamna 0.005 ETH
        assertEq(betting.ticketPriceWei(), 0.005 ether);
    }

    function test_TicketPriceFollowsTheFeed() public {
        feed.updateAnswer(4000e8);
        assertEq(betting.ticketPriceWei(), 0.0025 ether);
    }

    function test_PriceIsRoundedUp() public {
        feed.updateAnswer(3000e8); // 10 / 3000 ETH = 3,333,333,333,333,333.33... wei
        assertEq(betting.ticketPriceWei(), 3_333_333_333_333_334);
    }

    //1.3 Feed-urile cu 18 zecimale nu necesita scalare
    function test_FeedWith18Decimals() public {
        MockV3Aggregator feed18 = new MockV3Aggregator(18, 2000e18);
        TimestampBetting betting18 = new TimestampBetting(address(feed18), TICKET_USD, 1 days);

        assertEq(betting18.ticketPriceWei(), 0.005 ether);
    }

    //1.3 Feed-urile cu peste 18 zecimale sunt scalate la formatul comun cu 18 zecimale
    function test_FeedWith20Decimals() public {
        MockV3Aggregator feed20 = new MockV3Aggregator(20, 2000e20);
        TimestampBetting betting20 = new TimestampBetting(address(feed20), TICKET_USD, 1 days);

        assertEq(betting20.ticketPriceWei(), 0.005 ether);
    }

    function test_EnterWithExactPrice() public {
        uint256 price = betting.ticketPriceWei();
        vm.prank(alice);
        betting.enter{value: price}();
        assertEq(betting.numPlayers(), 1);
        assertEq(betting.pot(), price);
        assertEq(betting.potUsd(), TICKET_USD);
    }

    //1.1 ETH-ul platit in plus poate fi retras si nu mareste premiul rundei
    function test_OverpaymentIsRefundable() public {
        uint256 price = betting.ticketPriceWei();
        uint256 overpayment = 0.1 ether;
        uint256 balanceBefore = alice.balance;

        vm.prank(alice);
        betting.enter{value: price + overpayment}();

        assertEq(betting.pot(), price);
        assertEq(betting.refunds(alice), overpayment);

        vm.prank(alice);
        betting.claimRefund();
        assertEq(alice.balance, balanceBefore - price);
        assertEq(betting.refunds(alice), 0);
    }

    //1.2 Fiecare bilet cumparat primeste propria intrare, la acelasi pret
    function test_BuyMultipleTickets() public {
        uint256 price = betting.ticketPriceWei();
        uint256 count = 3;
        uint256 overpayment = 0.1 ether;

        vm.prank(alice);
        betting.buyTickets{value: price * count + overpayment}(count);

        assertEq(betting.numPlayers(), count);
        assertEq(betting.pot(), price * count);
        assertEq(betting.refunds(alice), overpayment);
    }

    function test_RevertWhen_BuyingZeroTickets() public {
        vm.expectRevert(BettingBase.InvalidTicketCount.selector);
        betting.buyTickets(0);
    }

    function test_RevertWhen_NotEnoughEth() public {
        uint256 price = betting.ticketPriceWei();
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(BettingBase.NotEnoughEth.selector, price - 1, price));
        betting.enter{value: price - 1}();
    }

    function test_RevertWhen_PriceIsStale() public {
        uint256 updatedAt = block.timestamp;
        vm.warp(block.timestamp + 3 hours + 1);
        vm.expectRevert(abi.encodeWithSelector(PriceConverter.StalePrice.selector, updatedAt, block.timestamp));
        betting.ticketPriceWei();
    }

    //1.4 Timestamp-urile viitoare sunt respinse explicit, fara underflow aritmetic
    function test_RevertWhen_PriceTimestampIsInTheFuture() public {
        uint256 futureTimestamp = block.timestamp + 1;
        feed.updateRoundData(2, ETH_USD, futureTimestamp, futureTimestamp);

        vm.expectRevert(
            abi.encodeWithSelector(PriceConverter.FuturePrice.selector, futureTimestamp, block.timestamp)
        );
        betting.ticketPriceWei();
    }

    function test_RevertWhen_PriceIsNotPositive() public {
        feed.updateAnswer(0);
        vm.expectRevert(abi.encodeWithSelector(PriceConverter.InvalidPrice.selector, int256(0)));
        betting.ticketPriceWei();
    }
}
