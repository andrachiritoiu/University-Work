// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {Vm} from "forge-std/Vm.sol";
import {MockV3Aggregator} from "@chainlink/contracts/src/v0.8/tests/MockV3Aggregator.sol";
import {VRFCoordinatorV2_5Mock} from "@chainlink/contracts/src/v0.8/vrf/mocks/VRFCoordinatorV2_5Mock.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {BettingBase} from "../src/BettingBase.sol";
import {VRFBetting} from "../src/VRFBetting.sol";

contract VRFBettingTest is Test {
    // Parametrii coordinator-ului mock: taxa de baza, pretul gas-ului si wei per LINK
    uint96 constant BASE_FEE = 0.1 ether;
    uint96 constant GAS_PRICE = 1 gwei;
    int256 constant WEI_PER_UNIT_LINK = 4e15;
    bytes32 constant KEY_HASH = bytes32(uint256(1)); // any value is accepted by the mock

    MockV3Aggregator feed;
    VRFCoordinatorV2_5Mock coordinator;
    VRFBetting betting;
    uint256 subId;

    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    address dave = makeAddr("dave");
    address mallory = makeAddr("mallory");

    function setUp() public {
        vm.warp(1_700_000_000);
        vm.roll(100);
        feed = new MockV3Aggregator(8, 2000e8);

        coordinator = new VRFCoordinatorV2_5Mock(BASE_FEE, GAS_PRICE, WEI_PER_UNIT_LINK);
        subId = coordinator.createSubscription();
        vm.deal(address(this), 1000 ether);
        coordinator.fundSubscriptionWithNative{value: 1000 ether}(subId);

        betting = new VRFBetting(address(feed), 10e18, 1 days, address(coordinator), KEY_HASH, subId);
        coordinator.addConsumer(subId, address(betting));

        address[4] memory players = [alice, bob, carol, dave];
        for (uint256 i; i < players.length; ++i) {
            vm.deal(players[i], 1 ether);
            uint256 price = betting.ticketPriceWei();
            vm.prank(players[i]);
            betting.enter{value: price}();
        }
    }

    function _draw() internal returns (uint256 requestId) {
        vm.warp(betting.roundEnd());
        betting.drawWinner();
        requestId = betting.lastRequestId();
    }

    //3.1 drawWinner doar trimite cererea VRF
    function test_DrawOnlyRequestsRandomness() public {
        uint256 requestId = _draw();
        assertGt(requestId, 0);
        assertEq(uint256(betting.state()), uint256(BettingBase.State.Drawing));
        assertEq(betting.lastWinner(), address(0));
        assertEq(betting.round(), 1);
    }

    function test_RevertWhen_EnterDuringDraw() public {
        uint256 price = betting.ticketPriceWei(); // read before the price becomes stale
        _draw();
        vm.deal(mallory, 1 ether);
        vm.prank(mallory);
        vm.expectRevert(BettingBase.DrawInProgress.selector);
        betting.enter{value: price}();
    }

    /// Coordinator-ul mock simuleaza nodul Chainlink si verificarea on-chain
    //3.1 Mock-ul nu da revert, dar emite success=false cand callback-ul nu are suficient gas
    function test_FulfillPicksWinner() public {
        uint256 requestId = _draw();
        vm.recordLogs();
        coordinator.fulfillRandomWords(requestId, address(betting));
        Vm.Log[] memory logs = vm.getRecordedLogs();

        bytes32 eventSignature =
            keccak256("RandomWordsFulfilled(uint256,uint256,uint256,uint96,bool,bool,bool)");
        bool eventFound;
        bool callbackSucceeded;
        for (uint256 i; i < logs.length; ++i) {
            if (logs[i].emitter == address(coordinator) && logs[i].topics[0] == eventSignature) {
                (,, bool nativePayment, bool success,) =
                    abi.decode(logs[i].data, (uint256, uint96, bool, bool, bool));
                assertTrue(nativePayment);
                callbackSucceeded = success;
                eventFound = true;
            }
        }

        assertTrue(eventFound, "RandomWordsFulfilled event missing");
        assertFalse(callbackSucceeded);
        assertEq(uint256(betting.state()), uint256(BettingBase.State.Drawing));
        assertEq(betting.round(), 1);
        assertEq(betting.lastWinner(), address(0));
    }

    //3.2 Oricine poate relansa cererea dupa 24 de ore
    function test_RetryDrawAfterTimeoutRecovers() public {
        _draw();
        uint256 retryAt = betting.lastRequestTimestamp() + betting.RETRY_DELAY();
        vm.expectRevert(abi.encodeWithSelector(VRFBetting.RetryTooEarly.selector, retryAt));
        betting.retryDraw();

        vm.warp(retryAt);
        betting.retryDraw();
        uint256 requestId = betting.lastRequestId();
        uint256[] memory words = new uint256[](1);
        words = _words(7, 8);

        coordinator.fulfillRandomWordsWithOverride(requestId, address(betting), words);
        assertEq(betting.lastWinner(), dave);
        assertEq(betting.lastSecondWinner(), carol);
        assertEq(uint256(betting.state()), uint256(BettingBase.State.Open));
    }

    //3.2 Owner-ul nu poate schimba un rezultat deja primit
    function test_OwnerCannotRetryToDiscardUnfavorableResult() public {
        vm.deal(address(this), 1 ether);
        uint256 price = betting.ticketPriceWei();
        betting.enter{value: price}();

        _draw();
        uint256 retryAt = betting.lastRequestTimestamp() + betting.RETRY_DELAY();
        vm.warp(retryAt);
        betting.retryDraw();
        uint256 requestId = betting.lastRequestId();
        coordinator.fulfillRandomWordsWithOverride(requestId, address(betting), _words(0, 1));

        assertEq(betting.winnings(address(this)), 0);
        vm.expectRevert(VRFBetting.NoPendingRequest.selector);
        betting.retryDraw();
    }

    //3.4 Doua cuvinte aleg doua bilete diferite si impart potul 80/20
    function test_SecondPrizeGoesToADifferentTicket() public {
        uint256 requestId = _draw();
        uint256 retryAt = betting.lastRequestTimestamp() + betting.RETRY_DELAY();
        vm.warp(retryAt);
        betting.retryDraw();
        requestId = betting.lastRequestId();

        uint256 pot = betting.pot();
        coordinator.fulfillRandomWordsWithOverride(requestId, address(betting), _words(7, 8));

        assertEq(betting.lastWinnerTicketIndex(), 3);
        assertEq(betting.lastSecondWinnerTicketIndex(), 2);
        assertTrue(betting.lastWinnerTicketIndex() != betting.lastSecondWinnerTicketIndex());
        assertEq(betting.winnings(dave), pot - (pot * 20 / 100));
        assertEq(betting.winnings(carol), pot * 20 / 100);
    }

    //3.3 Gas-ul callback-ului se masoara cu 4 jucatori
    function test_GasReport_FulfillRandomWords_4Players() public {
        _fulfillWithRetry();
    }

    //3.3 Gas-ul callback-ului se masoara cu 50 de jucatori
    function test_GasReport_FulfillRandomWords_50Players() public {
        _addPlayersUntil(50);
        _fulfillWithRetry();
    }

    //3.3 Gas-ul callback-ului se masoara cu 200 de jucatori
    function test_GasReport_FulfillRandomWords_200Players() public {
        _addPlayersUntil(200);
        _fulfillWithRetry();
    }

    // Verifica autentificarea coordinator-ului
    function test_RevertWhen_FulfilledByAnotherAddress() public {
        uint256 requestId = _draw();
        uint256[] memory words = _words(1, 0);

        vm.prank(mallory);
        vm.expectRevert(
            abi.encodeWithSelector(
                VRFConsumerBaseV2Plus.OnlyCoordinatorCanFulfill.selector, mallory, address(coordinator)
            )
        );
        betting.rawFulfillRandomWords(requestId, words);
    }

    // O extragere in asteptare nu poate fi inlocuita
    function test_RevertWhen_DrawTwice() public {
        _draw();
        vm.expectRevert(BettingBase.DrawInProgress.selector);
        betting.drawWinner();
    }

    //3.5 Mock-ul taxeaza subscription-ul in ETH
    function test_SubscriptionIsChargedInNativeToken() public {
        (uint96 linkBefore, uint96 nativeBefore,,,) = coordinator.getSubscription(subId);
        _draw();
        uint256 requestId = betting.lastRequestId();
        coordinator.fulfillRandomWords(requestId, address(betting));
        (uint96 linkAfter, uint96 nativeAfter,,,) = coordinator.getSubscription(subId);
        assertEq(linkAfter, linkBefore);
        assertLt(nativeAfter, nativeBefore);
    }

    function _fulfillWithRetry() internal {
        _draw();
        vm.warp(betting.lastRequestTimestamp() + betting.RETRY_DELAY());
        betting.retryDraw();
        coordinator.fulfillRandomWords(betting.lastRequestId(), address(betting));
    }

    function _addPlayersUntil(uint256 target) internal {
        uint256 price = betting.ticketPriceWei();
        for (uint256 i = betting.numPlayers(); i < target; ++i) {
            address player = vm.addr(i + 10_000);
            vm.deal(player, 1 ether);
            vm.prank(player);
            betting.enter{value: price}();
        }
    }

    function _words(uint256 first, uint256 second) internal pure returns (uint256[] memory words) {
        words = new uint256[](2);
        words[0] = first;
        words[1] = second;
    }
}
