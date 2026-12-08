// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {MockV3Aggregator} from "@chainlink/contracts/src/v0.8/tests/MockV3Aggregator.sol";
import {BettingBase} from "../src/BettingBase.sol";
import {PrevrandaoBetting} from "../src/PrevrandaoBetting.sol";
import {PrevrandaoAttacker} from "../src/PrevrandaoAttacker.sol";
import {BlockhashBetting} from "../src/BlockhashBetting.sol";
import {BlockhashAttacker} from "../src/BlockhashAttacker.sol";
import {TimestampBetting} from "../src/TimestampBetting.sol";
import {TimestampAttacker} from "../src/TimestampAttacker.sol";
import {OriginRestrictedTimestampBetting} from "../src/OriginRestrictedTimestampBetting.sol";
import {CommitRevealBetting} from "../src/CommitRevealBetting.sol";

contract RandomnessTest is Test {
    uint256 constant SLOT = 12;

    MockV3Aggregator feed;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address carol = makeAddr("carol");
    address dave = makeAddr("dave");
    address mallory = makeAddr("mallory");
    address[5] users;

    function setUp() public {
        vm.warp(1_700_000_000);
        vm.roll(100);
        feed = new MockV3Aggregator(8, 2000e8);
        users = [alice, bob, carol, dave, mallory];

        for (uint256 i; i < users.length; ++i) {
            vm.deal(users[i], 1 ether);
        }
    }

    //2.1 Conditional-execution functioneaza si cu prevrandao
    function test_PrevrandaoConditionalAttackSucceeds() public {
        PrevrandaoBetting target = new PrevrandaoBetting(address(feed), 10e18, 1 days);
        _enterFirstFour(target);
        vm.startPrank(mallory);
        PrevrandaoAttacker attacker = new PrevrandaoAttacker(target);
        attacker.buyTicket{value: target.ticketPriceWei()}();
        vm.stopPrank();

        uint256 pot = target.pot();
        uint256 balanceBefore = mallory.balance;
        uint256 end = target.roundEnd();
        vm.warp(end);
        bool won;

        for (uint256 attempt; attempt < 100 && !won; ++attempt) {
            vm.roll(block.number + 1);
            vm.prevrandao(bytes32(uint256(keccak256(abi.encode(attempt)))));
            if (attacker.predictedWinner() == address(attacker)) {
                vm.prank(mallory);
                attacker.attack();
                won = true;
            }
        }

        assertTrue(won, "conditional attack did not find a winning block");
        assertGe(block.timestamp, end);
        assertEq(target.lastWinner(), address(attacker));
        assertEq(mallory.balance, balanceBefore + pot);
    }

    //2.2 Conditional-execution functioneaza si cu hash-ul blocului anterior
    function test_BlockhashConditionalAttackSucceeds() public {
        BlockhashBetting target = new BlockhashBetting(address(feed), 10e18, 1 days);
        _enterFirstFour(target);
        vm.startPrank(mallory);
        BlockhashAttacker attacker = new BlockhashAttacker(target);
        attacker.buyTicket{value: target.ticketPriceWei()}();
        vm.stopPrank();

        uint256 pot = target.pot();
        uint256 balanceBefore = mallory.balance;
        uint256 end = target.roundEnd();
        vm.warp(end);
        bool won;

        for (uint256 attempt; attempt < 100 && !won; ++attempt) {
            vm.roll(block.number + 1);
            vm.setBlockhash(block.number - 1, keccak256(abi.encode(attempt)));
            if (attacker.predictedWinner() == address(attacker)) {
                vm.prank(mallory);
                attacker.attack();
                won = true;
            }
        }

        assertTrue(won, "conditional attack did not find a winning block");
        assertEq(target.lastWinner(), address(attacker));
        assertEq(mallory.balance, balanceBefore + pot);
    }

    //2.3 tx.origin blocheaza attacker-ul contract, dar un EOA poate apela in bloc castigator
    function test_TxOriginRestrictionDoesNotStopEoaAttack() public {
        OriginRestrictedTimestampBetting target =
            new OriginRestrictedTimestampBetting(address(feed), 10e18, 1 days);
        _enterFirstFour(target);
        vm.startPrank(mallory);
        TimestampAttacker attacker = new TimestampAttacker(target);
        attacker.buyTicket{value: target.ticketPriceWei()}();
        vm.stopPrank();

        uint256 end = target.roundEnd();
        for (uint256 slot; slot < 100; ++slot) {
            vm.warp(end + slot * SLOT);
            if (attacker.predictedWinner() == address(attacker)) {
                vm.expectRevert();
                vm.prank(mallory);
                attacker.attack();

                vm.prank(mallory, mallory);
                target.drawWinner();
                assertEq(target.lastWinner(), address(attacker));
                return;
            }
        }
        fail();
    }

    //2.4 Ultimul participant compara rezultatul cu reveal si fara reveal
    function test_LastRevealerCanChooseWhetherToReveal() public {
        CommitRevealBetting target = new CommitRevealBetting(address(feed), 10e18, 1 days, 1 hours);
        bytes32[5] memory secrets;
        secrets[1] = bytes32(uint256(2));
        secrets[2] = bytes32(uint256(3));
        secrets[3] = bytes32(uint256(4));

        bool partialChoosesMallory;
        for (uint256 candidate = 1; candidate < 10_000 && !partialChoosesMallory; ++candidate) {
            secrets[0] = bytes32(candidate);
            bytes32 partialEntropyCandidate = secrets[0] ^ secrets[1] ^ secrets[2] ^ secrets[3];
            partialChoosesMallory = uint256(partialEntropyCandidate) % users.length == users.length - 1;
        }
        assertTrue(partialChoosesMallory, "could not select a favorable non-reveal result");

        bool revealWouldLose;
        for (uint256 candidate = 1; candidate < 10_000 && !revealWouldLose; ++candidate) {
            secrets[4] = bytes32(candidate);
            bytes32 complete = secrets[0] ^ secrets[1] ^ secrets[2] ^ secrets[3] ^ secrets[4];
            revealWouldLose = uint256(complete) % users.length != users.length - 1;
        }
        assertTrue(revealWouldLose, "could not select an unfavorable reveal result");

        uint256 price = target.ticketPriceWei();
        for (uint256 i; i < users.length; ++i) {
            bytes32 commitment = keccak256(abi.encodePacked(secrets[i], users[i]));
            vm.prank(users[i]);
            target.enter{value: price}(commitment);
        }

        vm.warp(target.roundEnd());
        target.drawWinner();
        for (uint256 i; i < users.length - 1; ++i) {
            vm.prank(users[i]);
            target.revealSeed(secrets[i]);
        }

        bytes32 partialEntropy = target.revealedEntropy();
        uint256 revealResult = uint256(partialEntropy ^ secrets[4]) % users.length;
        uint256 withheldResult = uint256(partialEntropy) % users.length;
        assertTrue(revealResult != users.length - 1);
        assertEq(withheldResult, users.length - 1);

        vm.warp(target.revealDeadline() + 1);
        target.settleAfterTimeout();
        assertEq(target.lastWinner(), mallory);
    }

    //2.4 Runda se finalizeaza normal daca toti participantii dezvaluie secretul
    function test_CommitRevealSettlesWhenEveryoneReveals() public {
        CommitRevealBetting target = new CommitRevealBetting(address(feed), 10e18, 1 days, 1 hours);
        bytes32 entropy;
        uint256 price = target.ticketPriceWei();
        for (uint256 i; i < users.length; ++i) {
            bytes32 secret = bytes32(i + 1);
            entropy = entropy ^ secret;
            vm.prank(users[i]);
            target.enter{value: price}(keccak256(abi.encodePacked(secret, users[i])));
        }

        vm.warp(target.roundEnd());
        target.drawWinner();
        for (uint256 i; i < users.length; ++i) {
            vm.prank(users[i]);
            target.revealSeed(bytes32(i + 1));
        }

        address[] memory players = target.getPlayersForRound(1);
        assertEq(target.lastWinner(), players[uint256(entropy) % players.length]);
    }

    function _enterFirstFour(BettingBase target) private {
        uint256 price = target.ticketPriceWei();
        for (uint256 i; i < users.length - 1; ++i) {
            vm.prank(users[i]);
            target.enter{value: price}();
        }
    }
}
