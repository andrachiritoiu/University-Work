// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {VulnerableAuction, SecureAuction, Attacker} from "../src/Auction.sol";

contract AuctionTest is Test {
    VulnerableAuction vulnerable;
    SecureAuction secure;

    address seller = makeAddr("seller");
    address bidder1 = makeAddr("bidder1");
    address bidder2 = makeAddr("bidder2");
    address bidder3 = makeAddr("bidder3");

    function setUp() public {
        vulnerable = new VulnerableAuction(seller, 1 days);
        secure = new SecureAuction(seller, 1 days);
        vm.deal(bidder1, 10 ether);
        vm.deal(bidder2, 10 ether);
        vm.deal(bidder3, 10 ether);
    }

    /// Both auctions have the same interface, so one helper serves both.
    function _bid(address auction, address bidder, uint256 amount) internal {
        vm.prank(bidder);
        VulnerableAuction(auction).placeBid{value: amount}();
    }

    /// Moves past the deadline and ends the auction.
    function _end(address auction) internal {
        vm.warp(VulnerableAuction(auction).endTime());
        VulnerableAuction(auction).endAuction();
    }

    /// bidder2 wins with 5 ether; the attacker contract bids 1 ether. The auction holds 9 ether.
    function _prepare(address auction) internal returns (Attacker attacker) {
        _bid(auction, bidder1, 1 ether);
        _bid(auction, bidder2, 5 ether);
        _bid(auction, bidder3, 2 ether);

        attacker = new Attacker(auction);
        attacker.bid{value: 1 ether}();
        _end(auction);
    }

    // ---- VulnerableAuction ----

    function test_VulnerablePlaceBids() public {
        _bid(address(vulnerable), bidder1, 1 ether);
        _bid(address(vulnerable), bidder2, 2 ether);
        _bid(address(vulnerable), bidder3, 1.5 ether);

        assertEq(vulnerable.highestBidder(), bidder2);
        assertEq(vulnerable.highestBid(), 2 ether);
    }

    function test_AttackDrainsVulnerableAuction() public {
        Attacker attacker = _prepare(address(vulnerable));
        assertEq(address(vulnerable).balance, 9 ether);
        assertEq(address(attacker).balance, 0);

        attacker.attack();

        console.log("auction balance :", address(vulnerable).balance);
        console.log("attacker balance:", address(attacker).balance);
        assertEq(address(vulnerable).balance, 0);
        assertEq(address(attacker).balance, 9 ether);
    }

    function test_AttackerBidIsResetTooLate() public {
        _bid(address(vulnerable), bidder1, 2 ether);
        _bid(address(vulnerable), bidder2, 5 ether);
        Attacker attacker = new Attacker(address(vulnerable));
        attacker.bid{value: 1 ether}();
        assertEq(vulnerable.bids(address(attacker)), 1 ether);

        _end(address(vulnerable));
        attacker.attack();

        // The bid is 0 after the attack, but it was paid out several times.
        assertEq(vulnerable.bids(address(attacker)), 0);
        assertEq(address(attacker).balance, 8 ether);
    }

    // ---- SecureAuction ----

    function test_SecurePlaceBids() public {
        _bid(address(secure), bidder1, 1 ether);
        _bid(address(secure), bidder2, 2 ether);

        assertEq(secure.highestBidder(), bidder2);
        assertEq(secure.highestBid(), 2 ether);
    }

    function test_AttackFailsOnSecureAuction() public {
        Attacker attacker = _prepare(address(secure));

        vm.expectRevert(bytes("Attack failed"));
        attacker.attack();

        assertEq(address(secure).balance, 9 ether);
        assertEq(address(attacker).balance, 0);
    }

    function test_HonestWithdrawFromSecureAuction() public {
        _bid(address(secure), bidder1, 1 ether);
        _bid(address(secure), bidder2, 2 ether);
        _end(address(secure));

        vm.prank(bidder1);
        secure.withdraw();
        assertEq(bidder1.balance, 10 ether);

        vm.prank(bidder1);
        vm.expectRevert(bytes("No funds to withdraw"));
        secure.withdraw();
    }

    function test_SellerClaimsProceedsOnce() public {
        _bid(address(secure), bidder1, 1 ether);
        _bid(address(secure), bidder2, 2 ether);
        _end(address(secure));

        vm.prank(bidder2);
        vm.expectRevert(bytes("Only seller can claim"));
        secure.claimProceeds();

        vm.prank(seller);
        secure.claimProceeds();
        assertEq(seller.balance, 2 ether);

        vm.prank(seller);
        vm.expectRevert(bytes("Already claimed"));
        secure.claimProceeds();

        vm.prank(bidder1);
        secure.withdraw();
        assertEq(address(secure).balance, 0);

        vm.prank(bidder2);
        vm.expectRevert(bytes("Winner cannot withdraw"));
        secure.withdraw();
    }

    function test_RevertWhen_EndedBeforeDeadline() public {
        _bid(address(secure), bidder1, 1 ether);

        vm.warp(secure.endTime() - 1);
        vm.expectRevert(bytes("Auction still running"));
        secure.endAuction();
    }

    function test_RevertWhen_BidAfterDeadline() public {
        vm.warp(secure.endTime());
        vm.prank(bidder1);
        vm.expectRevert(bytes("Auction already ended"));
        secure.placeBid{value: 1 ether}();
    }
}
