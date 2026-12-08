// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {BettingBase} from "./BettingBase.sol";

/// @notice Demonstratie commit-reveal cu fallback, vulnerabila la alegerea ultimului participant
contract CommitRevealBetting is BettingBase {
    uint256 public immutable revealDuration;
    uint256 public revealDeadline;
    uint256 public participantCount;
    uint256 public revealedCount;
    bytes32 public revealedEntropy;

    mapping(uint256 => mapping(address => bytes32)) public commitments;
    mapping(uint256 => mapping(address => bool)) public revealed;

    event SeedCommitted(uint256 indexed round, address indexed participant, bytes32 commitment);
    event SeedRevealed(uint256 indexed round, address indexed participant);

    error MissingCommitment(address participant);
    error InvalidCommitment();
    error InvalidReveal();
    error AlreadyCommitted();
    error AlreadyRevealed();
    error CommitmentRequired();
    error RevealPeriodActive(uint256 revealDeadline);
    error RevealPeriodClosed(uint256 revealDeadline);
    error AllParticipantsRevealed();

    constructor(address feed, uint256 ticketPriceUsd_, uint256 roundDuration_, uint256 revealDuration_)
        BettingBase(feed, ticketPriceUsd_, roundDuration_)
    {
        revealDuration = revealDuration_;
    }

    //2.4 Commitment-ul este trimis impreuna cu biletul
    function enter(bytes32 commitment) external payable {
        if (commitment == bytes32(0)) revert InvalidCommitment();
        if (commitments[round][msg.sender] != bytes32(0)) revert AlreadyCommitted();

        commitments[round][msg.sender] = commitment;
        _buyTickets(1);
        emit SeedCommitted(round, msg.sender, commitment);
    }

    function enter() public payable override {
        revert CommitmentRequired();
    }

    function buyTickets(uint256) public payable override {
        revert CommitmentRequired();
    }

    function revealSeed(bytes32 secret) external {
        if (state != State.Drawing) revert DrawInProgress();
        if (block.timestamp > revealDeadline) revert RevealPeriodClosed(revealDeadline);
        bytes32 commitment = commitments[round][msg.sender];
        if (commitment == bytes32(0)) revert MissingCommitment(msg.sender);
        if (revealed[round][msg.sender]) revert AlreadyRevealed();
        if (keccak256(abi.encodePacked(secret, msg.sender)) != commitment) revert InvalidReveal();

        revealed[round][msg.sender] = true;
        revealedCount += 1;
        revealedEntropy = bytes32(uint256(revealedEntropy) ^ uint256(secret));
        emit SeedRevealed(round, msg.sender);

        if (revealedCount == participantCount) {
            _settle(uint256(revealedEntropy));
        }
    }

    function settleAfterTimeout() external {
        if (state != State.Drawing) revert DrawInProgress();
        if (block.timestamp <= revealDeadline) revert RevealPeriodActive(revealDeadline);
        if (revealedCount == participantCount) revert AllParticipantsRevealed();

        //2.4 Un secret nerevelat este echivalent cu zero in XOR-ul final
        _settle(uint256(revealedEntropy));
    }

    function _requestRandomness() internal override {
        participantCount = 0;
        revealedCount = 0;
        revealedEntropy = bytes32(0);
        revealDeadline = block.timestamp + revealDuration;

        address[] storage roundPlayers = playersByRound[round];
        participantCount = roundPlayers.length;
        for (uint256 i; i < roundPlayers.length; ++i) {
            if (commitments[round][roundPlayers[i]] == bytes32(0)) {
                revert MissingCommitment(roundPlayers[i]);
            }
        }
    }
}
