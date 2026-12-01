// SPDX-License-Identifier: GPL-3.0
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {AuctionFactory} from "../src/AuctionFactory.sol";
import {SecureAuction} from "../src/Auction.sol";

contract AuctionFactoryTest is Test {
    AuctionFactory factory;
    address creator1 = makeAddr("creator1");
    address creator2 = makeAddr("creator2");

    function setUp() public {
        factory = new AuctionFactory();
    }

    function test_CreateAuction() public {
        vm.prank(creator1);
        address auction = factory.createAuction(1 days);

        assertEq(factory.getAuctionCount(), 1);
        assertEq(factory.allAuctions(0), auction);

        (address creator, uint256 createdAt, bool exists) = factory.auctionInfo(auction);
        assertEq(creator, creator1);
        assertEq(createdAt, block.timestamp);
        assertTrue(exists);

        assertEq(SecureAuction(auction).seller(), creator1);
        assertEq(SecureAuction(auction).endTime(), block.timestamp + 1 days);
    }

    function test_CreatedAuctionAcceptsBids() public {
        SecureAuction auction = SecureAuction(factory.createAuction(1 days));

        hoax(creator2, 1 ether);
        auction.placeBid{value: 1 ether}();

        assertEq(auction.highestBidder(), creator2);
    }

    function test_TrackAuctionsByCreator() public {
        vm.startPrank(creator1);
        address first = factory.createAuction(1 days);
        address second = factory.createAuction(2 days);
        vm.stopPrank();
        vm.prank(creator2);
        address third = factory.createAuction(1 days);

        address[] memory auctions1 = factory.getAuctionsByCreator(creator1);
        assertEq(auctions1.length, 2);
        assertEq(auctions1[0], first);
        assertEq(auctions1[1], second);

        address[] memory auctions2 = factory.getAuctionsByCreator(creator2);
        assertEq(auctions2.length, 1);
        assertEq(auctions2[0], third);

        assertEq(factory.getAllAuctions().length, 3);
    }

    function test_EmitAuctionCreated() public {
        // The factory is a contract: its first CREATE uses nonce 1.
        address expected = vm.computeCreateAddress(address(factory), 1);

        vm.expectEmit(address(factory));
        emit AuctionFactory.AuctionCreated(expected, creator1, block.timestamp);
        vm.prank(creator1);
        factory.createAuction(1 days);
    }

    function test_RevertWhen_DurationIsZero() public {
        vm.expectRevert(bytes("Duration must be greater than 0"));
        factory.createAuction(0);
    }
}
