# Activity 8: Smart Contract Security & Design Patterns

This repository demonstrates:
- common smart contract vulnerabilities
- secure design patterns through practical auction examples.

---

## Solidity/Ethereum basics

### Members of address:
- **balance**: account balance.
- **code**: code for smart contract account.
- **send**: send given amount of Wei to Address, returns false on failure, forwards 2300 gas.
- **transfer**: send given amount of Wei to Address, reverts on failure, forwards 2300 gas.
- **call**(bytes memory): low-level CALL with the given payload, returns success condition and return data, forwards all available gas (at most 63/64 of it).
- **delegatecall**(bytes memory): low-level DELEGATECALL with the given payload, returns success condition and return data. Runs in the context of the caller (storage, `msg.sender`, `msg.value`).
- **staticcall**(bytes memory): like call, but reverts if the state is modified (read-only calls).

### Special functions
There are two special functions associated with eth transfers, receive() and fallback(). Both must be external; receive() must be payable, fallback() may be payable. Each contract has its own balance and may receive eth in the following ways:
- **constructor payable**: If the constructor of a contract is payable, when the contract is deployed the msg.value of the transaction calling the constructor will be deposited in the contract balance.

- **function payable**: If a function is payable, when the function is called with msg.value, msg.value will be added to the contract balance.

- **receive function**: each contract may have one receive function. This function is executed after a call to the contract with empty calldata, i.e. a plain transfer. A contract with neither a receive function nor a payable fallback rejects plain transfers.

- **fallback function**: each contract may have one fallback function. This function is executed after a call to the contract if no other function matches the call or if calldata is empty and there is no receive function. It receives eth only if it is marked payable. It is recommended to define a receive function even if a fallback function is defined to distinguish between transfers and other types of calls.

### Inheritance
Solidity supports multiple inheritance, polymorphism and overriding. Keywords this and super have the standard semantics: current contract, the parent of the current contract in the inheritance hierarchy. Keywords virtual and override are also used with the standard meaning: functions not yet implemented and functions that override the implementation from the base class.
“When a contract inherits from other contracts, only a single contract is created on the blockchain, and the code from all the base contracts is compiled into the created contract.”

---

## Attacks

### Denial of Service (DoS) Attack

**Vulnerability**: Contracts that send funds to multiple addresses in a single transaction can be blocked if any recipient refuses to accept payments.

**Example**: an auction whose `endAuction()` function refunds all losing bidders in a loop. If any bidder is a malicious contract that reverts in its `receive()` function, the entire transaction fails, preventing the auction from ending.

**Attack Vector**:
```solidity
// Malicious contract blocks auction
receive() external payable {
    revert("I refuse to receive money!");
}
```

**Files**: this attack has no contract in this project; it is the subject of Exercise 4 (`PushAuction`, `MaliciousRejecter`) of Laboratory 6. The auctions in `src/Auction.sol` already use the withdrawal pattern.

**Prevention**: Use the **Withdrawal Pattern** (see Design Patterns below).

---

### Re-entrancy Attack

**Vulnerability**: When a contract transfers funds before updating state, the recipient can call back into the contract and withdraw funds multiple times before the state is updated.

**Example**: `VulnerableAuction` in `src/Auction.sol` - The `withdraw()` function sends ETH before setting the bid balance to zero. An attacker's `fallback()` function can recursively call `withdraw()` to drain the contract.

**Attack Flow**:
1. Attacker calls `withdraw()`
2. Contract sends ETH → triggers attacker's `fallback()`
3. `fallback()` calls `withdraw()` again (bid still shows as non-zero)
4. Repeat until contract is drained

**Attack Vector**:
```solidity
// Attacker's fallback function recursively withdraws
fallback() external payable {
    if (msg.value > 0) {
        uint256 bidInfo = auction.bidInfo(address(this));
        uint256 getBackValue = bidInfo / 5;
        if (address(auction).balance >= getBackValue) {
            // Re-enter before state update
            (bool success,) = address(auction).call(abi.encodeWithSignature("withdraw()"));
            require(success);
        }
    }
}
```

**Files**:
- Vulnerable: `VulnerableAuction` in `src/Auction.sol` (see `withdraw()` function - transfer before state update)
- Attack: `Attacker` in `src/Auction.sol` (uses `fallback()` for re-entrancy)
- Secure: `SecureAuction` in `src/Auction.sol` (follows Checks-Effects-Interactions pattern)
- Tests: `test/Auction.t.sol`

**Prevention**: Follow the **Checks-Effects-Interactions (CEI)** pattern - always update state before external calls.

---

## Design Patterns

### Withdrawal Pattern (Pull over Push)

**Purpose**: Prevent DoS attacks by letting users withdraw their own funds instead of the contract pushing funds to them.

**Implementation**: Instead of sending refunds in a loop, mark funds as available for withdrawal. Each user calls `withdraw()` to pull their funds.

**Example**: `SecureAuction` in `src/Auction.sol`
```solidity
function withdraw() external {
    require(auctionEnded, "Auction not ended yet");
    require(msg.sender != highestBidder, "Winner cannot withdraw");

    uint256 refundAmount = bids[msg.sender];
    require(refundAmount > 0, "No funds to withdraw");

    // Checks-Effects-Interactions pattern
    bids[msg.sender] = 0; // Update state FIRST

    (bool success,) = msg.sender.call{value: refundAmount}("");
    require(success, "Withdrawal failed");

    emit Withdrawal(msg.sender, refundAmount);
}
```

**Benefits**:
- One user's failed withdrawal doesn't affect others
- Immune to DoS attacks
- Prevents re-entrancy when combined with CEI pattern

**Files**: `SecureAuction` in `src/Auction.sol`, tests in `test/Auction.t.sol`

---

### Factory Pattern

**Purpose**: Deploy multiple instances of a contract with consistent initialization and centralized tracking.

**Use Case**: Create individual auction contracts, all registered in a central factory.

**Implementation**: `src/AuctionFactory.sol` (excerpt)
```solidity
contract AuctionFactory {
    address[] public allAuctions;
    mapping(address => address[]) public auctionsByCreator;
    mapping(address => AuctionInfo) public auctionInfo;

    function createAuction(uint256 duration) external returns (address) {
        require(duration > 0, "Duration must be greater than 0");

        // Deploy new auction contract
        SecureAuction auction = new SecureAuction(msg.sender, duration);
        address auctionAddress = address(auction);

        allAuctions.push(auctionAddress);
        auctionsByCreator[msg.sender].push(auctionAddress);
        auctionInfo[auctionAddress] =
            AuctionInfo({creator: msg.sender, createdAt: block.timestamp, exists: true});

        emit AuctionCreated(auctionAddress, msg.sender, block.timestamp);
        return auctionAddress;
    }

    function getAuctionsByCreator(address creator) external view returns (address[] memory) {
        return auctionsByCreator[creator];
    }
}
```

**Benefits**:
- Consistent contract deployment
- Centralized registry of all instances
- Easy to track and query all contracts

**Note**: the creator is the seller of the new auction. Bids are accepted for `duration` seconds; after that, anyone can call `endAuction()` and the seller collects the winning bid with `claimProceeds()`.

**Files**: `src/AuctionFactory.sol`, tests in `test/AuctionFactory.t.sol`

---

### Proxy Pattern (Upgradeability)

**Purpose**: Allow contract logic to be upgraded while preserving storage and address.

**Use Case**: Fix bugs or add features to auction contracts without losing existing auction data or changing contract addresses.

**Implementation**: Separate storage (Proxy) from logic (Implementation). Excerpt from `src/AuctionProxy.sol`:
```solidity
// Proxy Contract - Holds state and delegates calls
contract AuctionProxy {
    address public implementation; // slot 0
    address public admin; // slot 1

    // Storage variables (must match implementation)
    mapping(address => uint256) public bids; // slot 2
    address public highestBidder; // slot 3
    uint256 public highestBid; // slot 4
    bool public auctionEnded; // slot 5
    mapping(address => uint256) public bidCount; // slot 6

    constructor(address _implementation) {
        implementation = _implementation;
        admin = msg.sender;
    }

    // Upgrade to new implementation
    function upgradeTo(address newImplementation) external {
        require(msg.sender == admin, "Only admin can upgrade");
        require(newImplementation != address(0), "Invalid implementation");

        implementation = newImplementation;
        emit Upgraded(newImplementation);
    }

    // Delegate all other calls to implementation
    fallback() external payable {
        address impl = implementation;
        require(impl != address(0), "Implementation not set");

        assembly {
            calldatacopy(0, 0, calldatasize())
            let result := delegatecall(gas(), impl, 0, calldatasize(), 0, 0)
            returndatacopy(0, 0, returndatasize())
            switch result
            case 0 { revert(0, returndatasize()) }
            default { return(0, returndatasize()) }
        }
    }

    // Ether is accepted only as a bid
    receive() external payable {
        revert("Use placeBid");
    }
}

// Implementation Contract - Contains logic
contract AuctionImplementationV1 {
    // Same storage layout as Proxy, including implementation and admin
    address public implementation;
    address public admin;
    mapping(address => uint256) public bids;
    address public highestBidder;
    uint256 public highestBid;
    bool public auctionEnded;
    mapping(address => uint256) public bidCount;

    function placeBid() external payable {
        // Logic here
    }

    function withdraw() external {
        // Logic here
    }

    // endAuction() and claimProceeds() can be called only by the admin, who is the seller
}
```

**Key Concepts**:
- **delegatecall**: Executes code from Implementation in Proxy's storage context
- **Storage Layout**: Implementation must match Proxy's variable order exactly
- **Upgradeability**: Change Implementation address to upgrade logic

**Storage layout check**: V2 may only append variables (`minimumBid`) after those of V1:
```bash
forge inspect AuctionProxy storageLayout
forge inspect AuctionImplementationV1 storageLayout
forge inspect AuctionImplementationV2 storageLayout
```

**Benefits**:
- Fix bugs without changing the contract users interact with
- Add new features while preserving state
- Maintain same contract address
- Preserve user balances and data

**Risks**:
- Storage collision if layouts don't match
- Admin key compromise = full control
- Increased complexity

**Files**: `AuctionProxy`, `AuctionImplementationV1` and `AuctionImplementationV2` in `src/AuctionProxy.sol`, tests in `test/ProxyPattern.t.sol`

---

## Setting up the project

Create a new Foundry project and copy into it the contracts and the tests of the laboratory:
```bash
forge init lab8
cd lab8
rm src/Counter.sol test/Counter.t.sol script/Counter.s.sol
cp <path to lab8>/src/*.sol src/
cp <path to lab8>/test/*.t.sol test/
forge build
```

## Running Tests
```bash
# Run all tests
forge test

# Run specific test file
forge test --match-path test/Auction.t.sol -vv
forge test --match-path test/AuctionFactory.t.sol
forge test --match-path test/ProxyPattern.t.sol

# Display the trace of the re-entrancy attack
forge test --match-test test_AttackDrainsVulnerableAuction -vvvv
```

## Upgrading the proxy on anvil

In the first terminal, start `anvil`; in the second, run:
```bash
export ETH_RPC_URL=http://127.0.0.1:8545
ANVIL_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80   # anvil account 0 (admin)
ALICE_KEY=0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d   # anvil account 1

forge create src/AuctionProxy.sol:AuctionImplementationV1 --private-key $ANVIL_KEY --broadcast
V1=<deployed contract address>
forge create src/AuctionProxy.sol:AuctionImplementationV2 --private-key $ANVIL_KEY --broadcast
V2=<deployed contract address>
forge create src/AuctionProxy.sol:AuctionProxy --private-key $ANVIL_KEY --broadcast --constructor-args $V1
PROXY=<deployed contract address>

cast send $PROXY "placeBid()" --value 2ether --private-key $ALICE_KEY
cast call $PROXY "highestBid()(uint256)"                             # 2 ether
cast call $V1 "highestBid()(uint256)"                                # 0: the state is in the proxy
cast storage $PROXY 0                                                # address of V1

cast send $PROXY "upgradeTo(address)" $V2 --private-key $ALICE_KEY   # reverts: Only admin can upgrade
cast send $PROXY "upgradeTo(address)" $V2 --private-key $ANVIL_KEY
cast storage $PROXY 0                                                # address of V2
cast call $PROXY "highestBid()(uint256)"                             # still 2 ether
cast send $PROXY "setMinimumBid(uint256)" 0.5ether --private-key $ANVIL_KEY
cast call $PROXY "minimumBid()(uint256)"                             # 0.5 ether
```

---

## ICO
An Initial Coin Offering (ICO) is a fundraising model that involves 
exchanging digital currencies for new issued coins or tokens, 
most commonly for ERC20 tokens or other types of tokens. 
Investors are informed about the project’s purposes 
in a white paper. If they decide to participate 
in the fundraising, they are rewarded with tokens or coins 
that they may further use as planned by the project initiators.

Create an ICO with the following specifications:

- Investors will receive a number of tokens in exchange 
for ethers (wei) at a specified price. The type of tokens is a newly created ERC20 token.

- Each unit of ERC20 token has a price. 
An investor can deposit the amount of ether (wei) equivalent to the desired number of tokens.

- The fundraising has the following parameters: startDate, endDate, owner, unitPrice and minTokens. 
The owner is the person that manages the event. minTokens represent the minimum number of tokens required by investors for the new ERC20 token to be emitted.

- If, between startDate and endDate, investors deposit 
an amount of wei enough to cover minTokens, 
the owner deploys the ERC20 token and distributes tokens to the investors.

- If, between startDate and endDate, 
the funds deposited by investors are insufficient to reach minTokens, the investors recover their sums with refund() (withdrawal pattern).

Required functions:
- initialize() - Constructor replacement for proxy pattern, set owner, startDate, endDate, unitPrice, minTokens
- invest() - Allow investors to deposit ETH, calculate number of tokens investor will receive.
- finalizeICO() - Called by owner after endDate
- refund() - Withdrawal pattern for failed ICO.

Required events:
```solidity
event InvestmentReceived(address indexed investor, uint256 amount, uint256 tokens);
event ICOFinalized(bool successful, uint256 totalRaised);
event TokensDistributed(address indexed investor, uint256 amount);
event RefundClaimed(address indexed investor, uint256 amount);
```

Upgraded implementation ideas:
- Bonus tokens for early investors (first 24 hours)
- Referral system (bonus for referring new investors)

---

## References

- [Solidity Security Best Practices](https://consensys.github.io/smart-contract-best-practices/)
- [OpenZeppelin Upgradeable Contracts](https://docs.openzeppelin.com/upgrades-plugins/1.x/)
- [Ethereum Smart Contract Security](https://ethereum.org/en/developers/docs/smart-contracts/security/)
- [Ethereum Solidity](https://docs.soliditylang.org/_/downloads/en/latest/pdf/)
- [Ethereum Smart Contract Best Practices](https://consensys.github.io/smart-contract-best-practices)

---
