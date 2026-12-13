---
name: hardhat-toolbox
description: Use alongside the `hardhat` skill when the project depends on `@nomicfoundation/hardhat-toolbox` (Hardhat 2). Covers ethers v6 on the Hardhat runtime (signers, `deployContract`, `getContractAt`, reads, writes, `connect`, sending ETH), and the Chai matchers for reverts, custom errors, events and balance changes.
metadata:
  package: "@nomicfoundation/hardhat-toolbox"
---

# Hardhat toolbox: ethers v6 + Chai

This skill builds on the **`hardhat`** skill. Load that first for commands, the local node,
Ignition and fixtures. The toolbox adds `ethers` (v6) to the Hardhat runtime, plus Chai
matchers, network helpers, coverage and the gas reporter.

```js
const { expect } = require("chai");
const { ethers } = require("hardhat");
```

## ethers: accounts and contracts

```js
// Accounts: the node's test accounts, #0 first
const [owner, alice, bob] = await ethers.getSigners();

// Deploy (artifacts are compiled automatically)
const foo = await ethers.deployContract("Foo", [/* constructor args */]);
await foo.waitForDeployment();
foo.target;                                   // the contract address

// Attach to an existing deployment (e.g. from `ignition deploy`)
const existing = await ethers.getContractAt("Foo", "0x5FbDB2315678afecb367f032d93F642f64180aa3");

// Reads (view/pure and public variables): free, return the value
const count = await foo.count();              // bigint, e.g. 1n
const rec = await foo.records(1);             // struct: rec.owner, rec.state, ...

// Writes: return a transaction response, not the function's return value
const tx = await foo.setValue(42);
const receipt = await tx.wait();              // receipt.gasUsed, receipt.logs

// Call as another account
await foo.connect(alice).setValue(7);

// Send ETH to a payable function
await foo.deposit({ value: ethers.parseEther("1") });

// Decode events from a receipt
receipt.logs.map((log) => foo.interface.parseLog(log)?.name);
```

To get a write function's return value without sending a transaction, use a static call:
`await foo.createThing.staticCall(args)`.

## Units and helpers

```js
ethers.parseEther("1.5");                     // 1500000000000000000n (wei)
ethers.formatEther(1500000000000000000n);     // "1.5"
ethers.keccak256(ethers.toUtf8Bytes("text")); // bytes32 hash
ethers.ZeroAddress;                           // 0x000...000
ethers.ZeroHash;                              // bytes32 zero
await ethers.provider.getBalance(address);    // bigint, in wei
await ethers.provider.getCode(address);       // "0x" if no contract there
```

Numbers from contracts are `bigint`: compare with `1n`, not `1`.

## Chai matchers

Pass the **unawaited** transaction to `expect`, then `await` the assertion.

```js
// Reverts
await expect(foo.connect(bob).adminOnly()).to.be.reverted;
await expect(foo.withdraw(0)).to.be.revertedWith("Amount must be > 0");   // require string
await expect(foo.connect(bob).adminOnly())
  .to.be.revertedWithCustomError(foo, "NotAdmin");                       // custom error
await expect(foo.pay({ value: 1 }))
  .to.be.revertedWithCustomError(foo, "WrongAmount")
  .withArgs(ethers.parseEther("1"), 1);

// Events
await expect(foo.setValue(42))
  .to.emit(foo, "ValueChanged")
  .withArgs(owner.address, 42);

// ETH balance changes (gas is excluded for the sender)
await expect(foo.withdraw(amount)).to.changeEtherBalance(owner, amount);
await expect(foo.pay({ value: amount }))
  .to.changeEtherBalances([owner, foo], [-amount, amount]);

// Plain values
expect(await foo.count()).to.equal(1n);
expect(await foo.listOf(owner.address)).to.deep.equal([1n, 2n]);
```

Wildcard argument: `const { anyValue } = require("@nomicfoundation/hardhat-chai-matchers/withArgs");`
then `.withArgs(anyValue, 42)`.

### Do not chain balance matchers after `emit`

`changeEtherBalance(s)` and `changeTokenBalance(s)` cannot be chained after `.emit(...)`;
Hardhat throws `HardhatChaiMatchersNonChainableMatcherError`. Keep the promise and assert
twice:

```js
const tx = foo.withdraw(amount);
await expect(tx).to.emit(foo, "Withdrawn").withArgs(owner.address, amount);
await expect(tx).to.changeEtherBalance(owner, amount);
```

## Console

`npx hardhat console --network localhost` gives a REPL with `ethers` already loaded:

```js
const c = await ethers.getContractAt("Foo", "<address>")
const [owner, alice] = await ethers.getSigners()
await c.count()                 // read: prints the value
await c.setValue(42)            // write: prints the transaction
```

`.exit` leaves the console; variables are lost and must be set again next time.
