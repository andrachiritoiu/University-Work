// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {AuctionProxy, AuctionImplementationV1, AuctionImplementationV2} from "../src/AuctionProxy.sol";

contract ProxyPatternTest is Test {
    AuctionProxy proxy;
    AuctionImplementationV1 implV1;
    AuctionImplementationV2 implV2;

    // The proxy address, seen through the interface of each implementation.
    AuctionImplementationV1 auctionV1;
    AuctionImplementationV2 auctionV2;

    address admin = makeAddr("admin");
    address bidder1 = makeAddr("bidder1");
    address bidder2 = makeAddr("bidder2");

    function setUp() public {
        implV1 = new AuctionImplementationV1();
        implV2 = new AuctionImplementationV2();
        vm.prank(admin);
        proxy = new AuctionProxy(address(implV1));

        auctionV1 = AuctionImplementationV1(address(proxy));
        auctionV2 = AuctionImplementationV2(address(proxy));
        vm.deal(bidder1, 10 ether);
        vm.deal(bidder2, 10 ether);
    }

    function _upgrade() internal {
        vm.prank(admin);
        proxy.upgradeTo(address(implV2));
    }

    function test_WorksWithV1() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 1 ether}();

        assertEq(auctionV1.highestBid(), 1 ether);
        assertEq(auctionV1.highestBidder(), bidder1);
    }

    function test_StateIsStoredInProxy() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 1 ether}();

        assertEq(address(proxy).balance, 1 ether);
        assertEq(address(implV1).balance, 0);
        assertEq(implV1.highestBid(), 0);
    }

    function test_UpgradePreservesState() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 2 ether}();

        vm.expectEmit(address(proxy));
        emit AuctionProxy.Upgraded(address(implV2));
        _upgrade();

        assertEq(proxy.implementation(), address(implV2));
        assertEq(auctionV2.highestBid(), 2 ether);
        assertEq(auctionV2.highestBidder(), bidder1);
        assertEq(auctionV2.bids(bidder1), 2 ether);
    }

    function test_WithdrawAfterUpgrade() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 1 ether}();
        _upgrade();
        vm.prank(bidder2);
        auctionV2.placeBid{value: 2 ether}();
        vm.prank(admin);
        auctionV2.endAuction();

        vm.prank(bidder1);
        auctionV2.withdraw();

        assertEq(bidder1.balance, 10 ether);
        assertEq(address(proxy).balance, 2 ether);
    }

    function test_NewFeaturesInV2() public {
        _upgrade();
        vm.prank(admin);
        auctionV2.setMinimumBid(0.5 ether);

        vm.prank(bidder1);
        vm.expectRevert(bytes("Bid below minimum"));
        auctionV2.placeBid{value: 0.1 ether}();

        vm.prank(bidder1);
        auctionV2.placeBid{value: 1 ether}();

        (uint256 total, uint256 count) = auctionV2.getBidStats(bidder1);
        assertEq(total, 1 ether);
        assertEq(count, 1);
    }

    function test_RevertWhen_NonAdminUpgrades() public {
        vm.prank(bidder1);
        vm.expectRevert(bytes("Only admin can upgrade"));
        proxy.upgradeTo(address(implV2));

        assertEq(proxy.implementation(), address(implV1));
    }

    function test_RevertWhen_UpgradeToZeroAddress() public {
        vm.prank(admin);
        vm.expectRevert(bytes("Invalid implementation"));
        proxy.upgradeTo(address(0));
    }

    function test_RevertWhen_NonAdminSetsMinimumBid() public {
        _upgrade();
        vm.prank(bidder1);
        vm.expectRevert(bytes("Only admin"));
        auctionV2.setMinimumBid(1 ether);
    }

    function test_AdminClaimsProceedsOnV1() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 1 ether}();
        vm.prank(admin);
        auctionV1.endAuction();

        vm.prank(admin);
        auctionV1.claimProceeds();
        assertEq(admin.balance, 1 ether);
        assertEq(address(proxy).balance, 0);
    }

    function test_AdminClaimsProceedsOnV2() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 1 ether}();
        _upgrade();
        vm.prank(admin);
        auctionV2.endAuction();

        vm.prank(bidder1);
        vm.expectRevert(bytes("Only admin"));
        auctionV2.claimProceeds();

        vm.prank(admin);
        auctionV2.claimProceeds();
        assertEq(admin.balance, 1 ether);
        assertEq(address(proxy).balance, 0);

        vm.prank(admin);
        vm.expectRevert(bytes("Already claimed"));
        auctionV2.claimProceeds();
    }

    function test_BidCountIsPreservedByUpgrade() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 1 ether}();
        _upgrade();
        vm.prank(bidder1);
        auctionV2.placeBid{value: 1 ether}();

        (uint256 total, uint256 count) = auctionV2.getBidStats(bidder1);
        assertEq(total, 2 ether);
        assertEq(count, 2);
    }

    function test_RevertWhen_ZeroBidOnV2() public {
        _upgrade();
        vm.prank(bidder1);
        vm.expectRevert(bytes("Bid must be greater than 0"));
        auctionV2.placeBid();
    }

    function test_RevertWhen_PlainTransferToProxy() public {
        vm.prank(bidder1);
        (bool ok,) = address(proxy).call{value: 1 ether}("");
        assertFalse(ok);
        assertEq(address(proxy).balance, 0);
    }

    function test_RevertWhen_NonAdminEndsAuction() public {
        vm.prank(bidder1);
        auctionV1.placeBid{value: 1 ether}();

        vm.prank(bidder1);
        vm.expectRevert(bytes("Only admin"));
        auctionV1.endAuction();

        _upgrade();
        vm.prank(bidder1);
        vm.expectRevert(bytes("Only admin"));
        auctionV2.endAuction();
    }
}
