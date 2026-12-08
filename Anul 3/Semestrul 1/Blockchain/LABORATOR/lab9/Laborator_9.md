# Oracles in practice: a betting pool with Chainlink Data Feeds and Chainlink VRF

## Solidity basics

The lecture on oracles presented the **oracle problem** and the design patterns through which off-chain data reaches a contract. This laboratory applies two of these patterns to a single application, a **betting pool** played in rounds:

- each ticket has a price fixed in **US dollars** and paid in **ether**; the conversion uses the ETH/USD price published by **Chainlink Data Feeds** (the *push* pattern: the price is already on-chain and is read in the same transaction);
- when a round ends, one ticket is drawn at random and its owner wins the pot. The random number is first taken from `block.timestamp`, which is attacked in the tests, and then obtained from **Chainlink VRF** (the *request–response* pattern: the answer arrives in a later transaction).

The prize is paid with the **withdrawal pattern** of Laboratory 6, and the contracts use custom errors, events and `try`/`catch` as in Laboratory 4.

### Reading a price feed

A Chainlink price feed is read through a **proxy** contract, whose address does not change when Chainlink replaces the aggregator behind it [1, 2]. The proxy implements `AggregatorV3Interface`:

```solidity
interface AggregatorV3Interface {
    function decimals() external view returns (uint8);
    function description() external view returns (string memory);
    function latestRoundData() external view returns (
        uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound
    );
    // ...
}
```

- **`answer`** is a signed integer (`int256`) and must be checked to be positive before it is converted to `uint256`.
- **`decimals()`** gives the number of decimals of `answer`. The USD feeds use **8 decimals**, not 18: an ETH/USD answer of `200000000000` means 2,000.00 USD.
- **`updatedAt`** is the time of the last update. A feed is updated on-chain when the price moves by more than its **deviation threshold**, or when the **heartbeat** has elapsed without an update. The contract must reject a price older than a limit chosen according to the heartbeat of the feed (`MAX_PRICE_DELAY`); otherwise, when the feed stops being updated, the contract keeps using an old price.
- On rollups, the contract must also check the **L2 sequencer uptime feed**, since the price cannot be updated while the sequencer is down [3].

The library `PriceConverter` of this laboratory scales the price to 18 decimals and converts between USD and wei. All amounts in USD also use 18 decimals, so that `10e18` means 10 USD:

```solidity
function getPrice(AggregatorV3Interface feed, uint256 maxDelay) internal view returns (uint256) {
    (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
    if (answer <= 0) revert InvalidPrice(answer);
    if (updatedAt == 0 || block.timestamp - updatedAt > maxDelay) revert StalePrice(updatedAt, block.timestamp);
    return uint256(answer) * 10 ** (18 - feed.decimals());
}

function usdToWei(AggregatorV3Interface feed, uint256 maxDelay, uint256 usdAmount) internal view returns (uint256) {
    uint256 price = getPrice(feed, maxDelay);
    return (usdAmount * 1e18 + price - 1) / price;   // rounded up
}
```

For a ticket of 10 USD and a price of 2,000 USD per ether:

```
ticketPriceWei = 10e18 * 1e18 / 2000e18 = 5e15 wei = 0.005 ether
```

The conversion is **rounded up**, as the number of points in Laboratory 4, so that the contract never receives less than the price of the ticket. The order of the operations matters: `usdAmount * 1e18 / price` keeps the precision, whereas `usdAmount / price * 1e18` gives zero for every ticket cheaper than one ether.

The functions of the library are `internal`, so their code is copied into the contract that uses them; the declaration `using PriceConverter for AggregatorV3Interface;` allows the call `priceFeed.usdToWei(MAX_PRICE_DELAY, ticketPriceUsd)`, in which `priceFeed` is passed as the first argument.

### Randomness from block data

A contract has no source of randomness of its own: every node must obtain exactly the same result when it re-executes a transaction. The values that look random are taken from the block [4, 5]:

| Value | Who knows it, and when |
|---|---|
| `block.timestamp` | In Proof-of-Stake, the timestamp of a block is `genesis time + 12 s × slot`. The timestamp of **every future block** is known in advance. |
| `block.prevrandao` | The RANDAO mix of the Beacon Chain (EIP-4399). It is known to everybody as soon as the previous block is published, and the proposer can bias it by not publishing its block. |
| `blockhash(block.number - 1)` | Known to everybody as soon as the previous block is published. |

The contract `TimestampBetting` chooses the winner as follows:

```solidity
uint256 randomness = uint256(keccak256(abi.encodePacked(block.timestamp, players.length)));
address winner = players[randomness % players.length];
```

Hashing with `keccak256` does not help: the hash of a known value is also known. There are two kinds of attack:

- **Prediction.** Anybody can compute the winner for any future timestamp, off-chain and without sending a transaction. Since `drawWinner` may be called by anyone once the round has ended, an attacker simply waits for a block in which it wins and calls `drawWinner` in that block.
- **Conditional execution.** A contract that calls `drawWinner` can compute the winner **in the same transaction**, with the same block data, and revert if it does not win. A failed attempt costs only the gas of a reverted call and changes nothing in the betting contract. This attack works with **any** value that the contract can read during the transaction, including `block.prevrandao` and `blockhash`.

Moreover, the proposer of the block chooses which transactions are included and in which order, and can drop the transaction of an honest caller. The value of the random number decides who receives the pot; whenever this value is larger than the reward of a block, the proposer has an incentive to manipulate it.

The general rule follows: **a random number must not be known, by anybody, before the moment after which the bets can no longer change.**

### Chainlink VRF

A **verifiable random function** (VRF) is computed with a secret key. For each input it has a single valid output, and the output comes with a **proof** that anybody can verify with the corresponding public key [6]. Chainlink VRF works as follows [7, 8]:

```
 VRFBetting                VRF Coordinator              Chainlink node (off-chain)
     │ requestRandomWords(req) │                                   │
     │────────────────────────▶│ emit RandomWordsRequested         │
     │      requestId          │──────────────────────────────────▶│ waits requestConfirmations blocks
     │◀────────────────────────│                                   │ output = VRF(sk, seed ‖ blockhash)
     │                         │  fulfillRandomWords(proof, ...)   │
     │                         │◀──────────────────────────────────│
     │                         │ verifies the proof on-chain,      │
     │ rawFulfillRandomWords   │ charges the subscription          │
     │◀────────────────────────│                                   │
```

- The seed of the request is combined with the hash of the block in which the request is included, which is not known when the request is sent. The node cannot choose the output: any other value has an invalid proof and is rejected by the coordinator.
- The random words become public only in the **second transaction**. When `drawWinner` returns, nobody, including the caller, knows the winner, so the conditional execution attack has nothing to test.
- **Subscription method:** a subscription, created at `vrf.chain.link`, holds LINK or native tokens and pays for the requests of the consumer contracts added to it. **Direct funding:** the consumer pays for each request itself, through a wrapper contract. This laboratory uses the subscription method.
- The consumer inherits **`VRFConsumerBaseV2Plus`**, which stores the address of the coordinator in `s_vrfCoordinator`. The coordinator calls `rawFulfillRandomWords`, which checks that `msg.sender` is the coordinator (error `OnlyCoordinatorCanFulfill`) and calls the `internal` function `fulfillRandomWords` written by the developer. `VRFConsumerBaseV2Plus` also inherits `ConfirmedOwner`, so the consumer has an `owner()` and the modifier `onlyOwner`.

The request has the following parameters (VRF v2.5):

```solidity
uint256 requestId = s_vrfCoordinator.requestRandomWords(
    VRFV2PlusClient.RandomWordsRequest({
        keyHash: keyHash,                         // gas lane: maximum gas price for the callback
        subId: subscriptionId,                    // subscription that pays
        requestConfirmations: 3,                  // blocks to wait before answering
        callbackGasLimit: 500_000,                // gas available to fulfillRandomWords
        numWords: 1,                              // number of random words
        extraArgs: VRFV2PlusClient._argsToBytes(VRFV2PlusClient.ExtraArgsV1({nativePayment: false}))
    })
);
```

| Parameter | Meaning |
|---|---|
| `keyHash` | Identifies the **gas lane**: the maximum gas price that the node will pay for the callback, and hence the maximum cost of a request. |
| `subId` | The subscription; the consumer must have been added to it with `addConsumer`. |
| `requestConfirmations` | The number of blocks the node waits before answering. More blocks make a reorganisation of the chain, which would change the block hash, less likely, but increase the latency. |
| `callbackGasLimit` | The gas given to `fulfillRandomWords`. If it is not enough, the callback fails, the request is still paid, and the coordinator **does not retry**. |
| `numWords` | Several independent words can be obtained with a single request. |
| `nativePayment` | `true`: pay in ether; `false`: pay in LINK. |

The documentation of Chainlink lists the security rules for consumers [9]. Those applied in `VRFBetting` are:

1. **`fulfillRandomWords` must not revert.** A reverted callback is not retried, and the contract stays blocked. An unknown request is therefore ignored with `return`, not rejected with `revert`.
2. **No input may change after the request.** `enter` is rejected while `state == Drawing`; otherwise an attacker who sees the random word in the mempool could buy the winning ticket before the callback is executed.
3. **A request cannot be cancelled or repeated.** If the owner (or anybody) could send a new request, they could discard the results they do not like (*re-roll*). `drawWinner` reverts while a draw is in progress.
4. **The callback gas must be sufficient.** `_settle` deletes the array of players; its cost grows with the number of tickets.

### Testing with mocks

On `anvil` and in tests there is neither a price feed nor a Chainlink node. The package of Chainlink contracts provides two **mocks** [10]:

- `MockV3Aggregator(uint8 decimals, int256 initialAnswer)` implements `AggregatorV3Interface`; `updateAnswer(int256)` sets a new price with `updatedAt = block.timestamp`, and `updateRoundData` sets an arbitrary `updatedAt`;
- `VRFCoordinatorV2_5Mock(uint96 baseFee, uint96 gasPrice, int256 weiPerUnitLink)` implements the subscriptions (`createSubscription`, `fundSubscription`, `addConsumer`) and `requestRandomWords`. It does not answer by itself: the test plays the role of the node and calls `fulfillRandomWords(requestId, consumer)`, which generates the words as `keccak256(abi.encode(requestId, i))`, or `fulfillRandomWordsWithOverride(requestId, consumer, words)`, which delivers chosen words. The mock does not verify any proof.

The contracts of the application depend only on the interfaces, so the same code is deployed on `anvil` with the mocks and on Sepolia with the real feed and coordinator; only the addresses given to the constructor change.

### The contracts of the laboratory

| File | Contents |
|---|---|
| `src/PriceConverter.sol` | Library: price of ETH in USD, conversions USD ↔ wei, checks of the price. |
| `src/BettingBase.sol` | Abstract contract: tickets priced in USD, rounds, `drawWinner`, `_settle`, `withdraw`. The source of randomness is the virtual function `_requestRandomness`. |
| `src/TimestampBetting.sol` | **Insecure** version: `_requestRandomness` hashes `block.timestamp` and calls `_settle` immediately. |
| `src/TimestampAttacker.sol` | Contract that buys one ticket and calls `drawWinner` only in a block in which it wins. |
| `src/VRFBetting.sol` | Version with Chainlink VRF: `_requestRandomness` sends a request, and `fulfillRandomWords` calls `_settle`. |
| `test/PriceFeed.t.sol` | Conversions, rounding, stale and invalid prices. |
| `test/TimestampBetting.t.sol` | Prediction of the winner and the attack. |
| `test/VRFBetting.t.sol` | Request, fulfilment, access control of the callback, payment of the subscription. |

A round goes through two states:

```
           enter() ...                  drawWinner()                     _settle(randomness)
  Open ─────────────────▶ roundEnd ─────────────────────▶ Drawing ─────────────────────────────▶ Open (round + 1)
                                    (no players: new roundEnd)        TimestampBetting: same transaction
                                                                      VRFBetting: in the VRF callback
```

`_settle` credits the pot to the winner in `winnings`, deletes the players and starts the next round; the winner recovers the prize with `withdraw`, which follows checks–effects–interactions. At any moment, `address(this).balance == pot + totalOwed`.


## Practical work

### Step 1: Setting up the project

Create a new Foundry project, install the Chainlink contracts, and copy the contracts and the tests of the laboratory:

```bash
forge init lab9
cd lab9
rm src/Counter.sol test/Counter.t.sol script/Counter.s.sol
forge install smartcontractkit/chainlink-brownie-contracts
cp <path to lab9>/remappings.txt .
cp <path to lab9>/src/*.sol src/
cp <path to lab9>/test/*.t.sol test/
forge build
```

The file `remappings.txt` maps the import prefix `@chainlink/contracts/` to `lib/chainlink-brownie-contracts/contracts/`, the copy of the npm package `@chainlink/contracts` maintained for Foundry and Brownie. Find in `lib/` the files `AggregatorV3Interface.sol`, `VRFConsumerBaseV2Plus.sol`, `VRFV2PlusClient.sol`, `MockV3Aggregator.sol` and `VRFCoordinatorV2_5Mock.sol`, and read the functions used by the laboratory.

In the first terminal, start `anvil`; in the second, set the usual variables:

```bash
export ETH_RPC_URL=http://127.0.0.1:8545
ANVIL_KEY=0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80   # anvil account 0
ALICE_KEY=0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d   # anvil account 1
BOB_KEY=0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a     # anvil account 2
```

### Step 2: Prices in USD on `anvil`

Deploy a mock ETH/USD feed with 8 decimals and a price of 2,000 USD, and a `TimestampBetting` with tickets of 10 USD and rounds of 5 minutes:

```bash
forge create lib/chainlink-brownie-contracts/contracts/src/v0.8/tests/MockV3Aggregator.sol:MockV3Aggregator \
  --private-key $ANVIL_KEY --broadcast --constructor-args 8 200000000000
FEED=<deployed contract address>
forge create src/TimestampBetting.sol:TimestampBetting --private-key $ANVIL_KEY --broadcast \
  --constructor-args $FEED 10000000000000000000 300
BET=<deployed contract address>

cast call $FEED "latestRoundData()(uint80,int256,uint256,uint256,uint80)"
cast call $BET "ticketPriceWei()(uint256)"                           # 5000000000000000 = 0.005 ether
```

`cast` prints large numbers followed by their scientific notation in brackets, e.g. `5000000000000000 [5e15]`; `cut -d' ' -f1` keeps only the number. Buy two tickets and display the pot:

```bash
PRICE=$(cast call $BET "ticketPriceWei()(uint256)" | cut -d' ' -f1)
cast send $BET "enter()" --value $PRICE --private-key $ALICE_KEY
cast send $BET "enter()" --value $((PRICE - 1)) --private-key $BOB_KEY       # reverts: NotEnoughEth
cast send $BET "enter()" --value $PRICE --private-key $BOB_KEY
cast call $BET "potUsd()(uint256)"                                   # 20e18 = 20 USD
```

Change the price of ether and check that the price of the ticket in wei changes, whereas its price in USD does not:

```bash
cast send $FEED "updateAnswer(int256)" 250000000000 --private-key $ANVIL_KEY   # 2,500 USD
cast call $BET "ticketPriceWei()(uint256)"                           # 0.004 ether
cast call $BET "potUsd()(uint256)"                                   # 25 USD: the pot is in ether
```

Make the price stale by advancing the time of `anvil` by more than `MAX_PRICE_DELAY` (3 hours), and try to read the price again:

```bash
cast rpc evm_increaseTime 10801
cast rpc evm_mine
cast call $BET "ticketPriceWei()(uint256)"                           # reverts: StalePrice(...)
cast decode-error <error data> --sig "StalePrice(uint256,uint256)"
```

Note that the round of 5 minutes has also ended. Call `drawWinner`: which function of `PriceConverter` is not called by `drawWinner`, and why can the round end although the price is stale?

```
cast send $BET "drawWinner()" --private-key $ANVIL_KEY
cast call $BET "lastWinner()"
```

The same cases are verified by the tests of `test/PriceFeed.t.sol`:

```bash
forge test --match-contract PriceFeedTest -vv
```

### Step 3: Why `block.timestamp` must not be used

The tests of `test/TimestampBetting.t.sol` place the block timestamps on slot boundaries, as on the Ethereum mainnet: `genesis + 12 s × slot`. In `setUp`, four honest players buy one ticket each.

`test_OutcomeIsPredictable` computes the winner in the test, **before** `drawWinner` is called, and checks the result after the call. `test_FutureOutcomesAreKnown` prints the index of the winner for each of the next ten slots after the end of the round:

```bash
forge test --match-test test_FutureOutcomesAreKnown -vv
```

Each line of the output is information that every user has, without sending any transaction, before the round ends.

In `test_AttackerWinsByChoosingTheBlock`, Mallory deploys `TimestampAttacker` and buys **one** ticket out of five. After the end of the round, she calls `attack()` once per block:

```solidity
function attack() external {
    require(msg.sender == owner, "Not owner");
    require(predictedWinner() == address(this), "Not a winning block");
    target.drawWinner();
    target.withdraw();
    (bool success,) = owner.call{value: address(this).balance}("");
    require(success, "Transfer failed");
}
```

Run the test and display the number of blocks Mallory had to wait:

```bash
forge test --match-test test_AttackerWinsByChoosingTheBlock -vv
forge test --match-test test_AttackerWinsByChoosingTheBlock -vvvv
```

With five tickets, an honest player wins with probability 1/5; Mallory wins with probability 1, after waiting on average five blocks, i.e. one minute. In the trace, find the reverted attempts and the successful one. `test_FailedAttemptChangesNothing` checks that a failed attempt leaves the betting contract unchanged: the revert undoes everything, as in Scenario 1 of Laboratory 4, and the only cost is the gas of the reverted call.

### Step 4: Chainlink VRF in tests

In `test/VRFBetting.t.sol`, `setUp` deploys the mock feed and the mock coordinator, creates and funds a subscription, deploys `VRFBetting` and adds it as a consumer:

```solidity
coordinator = new VRFCoordinatorV2_5Mock(BASE_FEE, GAS_PRICE, WEI_PER_UNIT_LINK);
subId = coordinator.createSubscription();
coordinator.fundSubscription(subId, 1000 ether);       // 1,000 (mock) LINK
betting = new VRFBetting(address(feed), 10e18, 1 days, address(coordinator), KEY_HASH, subId);
coordinator.addConsumer(subId, address(betting));
```

Run the tests:

```bash
forge test --match-contract VRFBettingTest -vv
forge test --match-test test_FulfillPicksWinner -vvvv
```

The tests show the following properties:

- `test_DrawOnlyRequestsRandomness`: at the end of the transaction `drawWinner`, the state is `Drawing`, `lastWinner` is zero and the round has not changed. A `TimestampAttacker` adapted to `VRFBetting` would have nothing to compare.
- `test_RevertWhen_EnterDuringDraw` and `test_RevertWhen_DrawTwice`: no ticket can be bought and no second request can be sent while the draw is in progress.
- `test_FulfillPicksWinner`: the mock coordinator, in the role of the Chainlink node, delivers the words; in the trace, follow the calls `VRFCoordinatorV2_5Mock::fulfillRandomWords` → `VRFBetting::rawFulfillRandomWords` → `WinnerSelected`, and the event `RandomWordsFulfilled` of the coordinator.
- `test_WinnerIsRandomWordModuloPlayers`: with the word 7 and four players, the winner is `players[7 % 4] = players[3]`, i.e. Dave.
- `test_RevertWhen_FulfilledByAnotherAddress`: Mallory cannot deliver a word of her choice, because `rawFulfillRandomWords` accepts only the coordinator.
- `test_SubscriptionIsCharged`: the balance of the subscription decreases. Using the formula of the mock, `payment = (baseFee + gasUsed × gasPrice) × 1e18 / weiPerUnitLink`, compute the payment from the gas of the callback shown in the trace.

### Step 5: The two transactions of VRF on `anvil`

Restart `anvil` (the time was advanced in Step 2), set the variables again, and deploy the feed, the mock coordinator and a subscription. The identifier of the subscription is the first topic of the event `SubscriptionCreated(uint256 indexed subId, address owner)`:

```bash
forge create lib/chainlink-brownie-contracts/contracts/src/v0.8/tests/MockV3Aggregator.sol:MockV3Aggregator \
  --private-key $ANVIL_KEY --broadcast --constructor-args 8 200000000000
FEED=<deployed contract address>
forge create lib/chainlink-brownie-contracts/contracts/src/v0.8/vrf/mocks/VRFCoordinatorV2_5Mock.sol:VRFCoordinatorV2_5Mock \
  --private-key $ANVIL_KEY --broadcast --constructor-args 100000000000000000 1000000000 4000000000000000
COORD=<deployed contract address>

SUB=$(cast send $COORD "createSubscription()" --private-key $ANVIL_KEY --json | jq -r '.logs[0].topics[1]')
SUB=$(cast to-dec $SUB)
cast send $COORD "fundSubscription(uint256,uint256)" $SUB 1000ether --private-key $ANVIL_KEY
```

Deploy `VRFBetting` and add it to the subscription:

```bash
KEY_HASH=0x787d74caea10b2b357790d5b5247c2f63d1d91572a9846f780606e4d953677ae

forge create lib/chainlink-brownie-contracts/contracts/src/v0.8/tests/MockV3Aggregator.sol:MockV3Aggregator \
  --private-key $ANVIL_KEY --broadcast --constructor-args 8 200000000000
FEED=<deployed contract address>

forge create src/VRFBetting.sol:VRFBetting --private-key $ANVIL_KEY --broadcast \
  --constructor-args $FEED 10000000000000000000 300 $COORD $KEY_HASH $SUB
BET=<deployed contract address>
cast send $COORD "addConsumer(uint256,address)" $SUB $BET --private-key $ANVIL_KEY
```

Alice and Bob buy tickets; the round ends; anyone calls `drawWinner`:

```bash
PRICE=$(cast call $BET "ticketPriceWei()(uint256)" | cut -d' ' -f1)
cast send $BET "enter()" --value $PRICE --private-key $ALICE_KEY
cast send $BET "enter()" --value $PRICE --private-key $BOB_KEY
cast rpc evm_increaseTime 301 && cast rpc evm_mine
cast send $BET "drawWinner()" --private-key $BOB_KEY
REQ=$(cast call $BET "lastRequestId()(uint256)")
cast call $BET "state()(uint8)"                                      # 1 = Drawing
cast call $BET "lastWinner()(address)"                               # 0x000...0
```

The first transaction has ended and the winner is unknown. Display the events of the coordinator, then send the second transaction, playing the role of the Chainlink node:

```bash
cast logs --from-block 0 --address $COORD
cast send $COORD "fulfillRandomWords(uint256,address)" $REQ $BET --private-key $ANVIL_KEY
cast call $BET "lastWinner()(address)"
cast call $BET "round()(uint256)"                                    # 2
```

The winner withdraws the prize with `cast send $BET "withdraw()" --private-key <key of the winner>`. Try to deliver the words directly to the consumer, from Bob's account:

```bash
cast send $BET "rawFulfillRandomWords(uint256,uint256[])" $REQ "[1]" --private-key $BOB_KEY   # reverts
```

Decode the error with `cast decode-error` and the signature `OnlyCoordinatorCanFulfill(address,address)`.

### Step 6 (optional): Sepolia

On Sepolia, the same contract is deployed with the real ETH/USD feed and the real VRF v2.5 coordinator [11, 12]:

| Parameter | Sepolia |
|---|---|
| ETH/USD feed (proxy) | `0x694AA1769357215DE4FAC081bf1f309aDC325306` |
| VRF v2.5 coordinator | `0x9DdfaCa8183c41ad55329BdeeD9F6A8d53168B1B` |
| key hash (500 gwei lane) | `0x787d74caea10b2b357790d5b5247c2f63d1d91572a9846f780606e4d953677ae` |
| LINK token | `0x779877A7B0D9E8603169DdbD7836e478b4624789` |

1. Obtain testnet LINK and Sepolia ETH from `faucets.chain.link`.
2. On `vrf.chain.link`, connect MetaMask, create a subscription and fund it with LINK. Note the subscription ID.
3. Deploy `VRFBetting` with the addresses above, the subscription ID and a short round (e.g. 600 seconds), and add its address as a consumer on `vrf.chain.link`.
4. Buy tickets from two accounts (yours and a colleague's), wait for the end of the round and call `drawWinner`.
5. On Etherscan, find the transaction of the coordinator that called your contract. How many blocks after the request was it included, and how much LINK did the request cost?

Check on `data.chain.link` the heartbeat and the deviation threshold of the ETH/USD feed on Sepolia, and verify that `MAX_PRICE_DELAY` is larger than the heartbeat. Record the addresses and the transaction hashes in the report.


## Exercises

### Exercise 1: Price feeds

1. `enter` keeps in the pot any ether sent above the price of the ticket. Change it so that the excess is recorded in a mapping `refunds` and can be recovered with a function `claimRefund()` (withdrawal pattern). Why is it better not to send the excess back immediately with `call`?
2. Add a function `buyTickets(uint256 count)` that buys several tickets in one transaction. How many entries does it add to `players`, and what is the consequence for the gas of `_settle` (see Exercise 3.3)?
3. Write a test with a feed of **18 decimals** and one with **20 decimals**. Which line of `PriceConverter` fails for the second, and how should it be generalised?
4. Use `updateRoundData` to set an `updatedAt` **in the future**. What happens in `getPrice`, and why? Add the appropriate check and a test.
5. A contract could use as the price the ratio of the reserves of a Uniswap pool instead of a Chainlink feed. Using the lecture on oracle manipulation, explain how an attacker with a flash loan could then buy tickets at a fraction of their price.

### Exercise 2: Randomness from the block

1. Write `PrevrandaoBetting`, in which the winner is derived from `block.prevrandao`, and adapt `TimestampAttacker`. Use the cheatcode `vm.prevrandao(bytes32)` to set a different value in each block, and show that the conditional execution attack still succeeds.
2. Do the same with `blockhash(block.number - 1)` (cheatcodes `vm.roll` and `vm.setBlockhash`).
3. Restrict `drawWinner` with `require(msg.sender == tx.origin)`, so that it cannot be called by a contract. Does `TimestampAttacker` still work? Explain why the restriction does not stop an attacker who computes the winner off-chain (Step 3) and sends `drawWinner` only in a winning block. Which honest users are excluded by the restriction (Laboratory 6, Exercise 3.4)?
4. Implement a **commit–reveal** version: each player sends `keccak256(abi.encodePacked(secret, msg.sender))` with the ticket, reveals `secret` after the end of the round, and the winner is derived from the XOR of the revealed secrets. Write a test that shows the weakness of the scheme: the last player to reveal computes both possible results and decides whether to reveal. How can a deposit that is lost by players who do not reveal limit this attack?

### Exercise 3: Chainlink VRF

1. Set `CALLBACK_GAS_LIMIT` to 30,000 and run `test_FulfillPicksWinner` with `-vvvv`. Does the call of the mock coordinator revert? Find the field `success` of the event `RandomWordsFulfilled`. In which state is the betting contract left?
2. To recover from the situation of point 1, add a function `retryDraw()` that sends a new request if no answer has arrived within `24 hours`. Who may call it, and why must it **not** be possible to call it before the timeout? Write a test in which the owner tries to discard an unfavourable result.
3. Measure with `forge test --gas-report` the gas of `fulfillRandomWords` for 4, 50 and 200 players. From which number of players is 500,000 gas not enough? Rewrite `_settle` so that its cost does not depend on the number of players (hint: keep the players of each round in `mapping(uint256 => address[])` and do not delete them).
4. Request `NUM_WORDS = 2` and use the second word to award a second prize, of 20% of the pot, to another ticket. Make sure that the two winners are different tickets.
5. Change `VRFBetting` to pay for the requests in ether (`nativePayment: true`). Which function of the mock coordinator funds the subscription in ether? Write the corresponding test.
6. Explain why `requestConfirmations` must be larger on a chain where reorganisations are frequent. What could a validator do with a request answered after 0 confirmations?

### Exercise 4: The complete application

Combine the contracts of the laboratory into a single application: a pool on the result of a coin toss, in which players bet a **variable amount in USD** (minimum 5 USD, maximum 100 USD) on *heads* or *tails*; after the round, the result is drawn with VRF, and the winners share the pot **in proportion to their bets**, minus a fee of 2% for the owner. Use the withdrawal pattern for all payments, and write tests for: the limits in USD; a round in which only one side has bets; a round in which nobody wins; and the invariant `address(this).balance == sum of the amounts owed`.


## References

1. Chainlink documentation, *Using Data Feeds*. https://docs.chain.link/data-feeds/using-data-feeds
2. Chainlink documentation, *Data Feeds API reference* (`AggregatorV3Interface`). https://docs.chain.link/data-feeds/api-reference
3. Chainlink documentation, *L2 sequencer uptime feeds*. https://docs.chain.link/data-feeds/l2-sequencer-feeds
4. A. Beregszaszi, M. Kalinin, *EIP-4399: Supplant DIFFICULTY opcode with PREVRANDAO*. https://eips.ethereum.org/EIPS/eip-4399
5. Solidity documentation, *Block and transaction properties*. https://docs.soliditylang.org/en/latest/units-and-global-variables.html#block-and-transaction-properties
6. S. Micali, M. Rabin, S. Vadhan, *Verifiable random functions*, FOCS 1999.
7. Chainlink documentation, *Chainlink VRF v2.5*. https://docs.chain.link/vrf
8. Chainlink documentation, *Subscription method*. https://docs.chain.link/vrf/v2-5/overview/subscription
9. Chainlink documentation, *VRF security considerations*. https://docs.chain.link/vrf/v2-5/security
10. Chainlink documentation, *Local testing using a mock subscription contract*. https://docs.chain.link/vrf/v2-5/subscription/test-locally
11. Chainlink documentation, *Price feed contract addresses*. https://docs.chain.link/data-feeds/price-feeds/addresses
12. Chainlink documentation, *VRF supported networks*. https://docs.chain.link/vrf/v2-5/supported-networks
13. Foundry Book, *Cheatcodes reference* (`warp`, `roll`, `prevrandao`, `setBlockhash`, `expectRevert`). https://getfoundry.sh/reference/cheatcodes/overview

Additional resources:

- [Chainlink Data Feeds: data.chain.link](https://data.chain.link)
- [Chainlink VRF subscription manager](https://vrf.chain.link)
- [Chainlink faucets](https://faucets.chain.link)
- [chainlink-brownie-contracts](https://github.com/smartcontractkit/chainlink-brownie-contracts)

> **Note on the preparation of this document.** Parts of this laboratory guide were drafted with the assistance of Claude (Anthropic), an AI assistant.
