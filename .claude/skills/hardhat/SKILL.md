---
name: hardhat
description: Use when working with this Hardhat 2 JavaScript project: compiling, running the local node, deploying with Ignition, using the Hardhat console, writing Mocha tests, or editing hardhat.config.js. Covers the Hardhat 2 commands, project layout, the hardhat runtime (`hre`), network helpers and fixtures. For ethers contract calls and Chai assertions, also load the `hardhat-toolbox` skill.
metadata:
  package: "hardhat"
---

# Hardhat 2

This project uses **Hardhat 2** (`hardhat@^2`) as a **CommonJS JavaScript** project with
`@nomicfoundation/hardhat-toolbox` (ethers v6, Mocha, Chai matchers). For contract calls and
assertions, also load the **`hardhat-toolbox`** skill.

Do not use Hardhat 3 features here: no `network.create()`, no `hardhat.config.ts` or ESM,
no Solidity (`.t.sol`) tests, no `hardhat test nodejs`, no viem toolbox, no `hardhat build`.

## Layout

```text
contracts/              Solidity sources (*.sol)
test/                   Mocha tests (*.js)
ignition/modules/       Hardhat Ignition deployment modules (*.js)
scripts/                Standalone scripts run with `npx hardhat run`
hardhat.config.js       CommonJS config: require(...) and module.exports
```

## Commands

```bash
npx hardhat compile                 # compile contracts into artifacts/
npx hardhat test                    # run Mocha tests in test/
npx hardhat test test/Foo.js        # run one test file
npx hardhat coverage                # Solidity coverage (solidity-coverage, from the toolbox)
REPORT_GAS=true npx hardhat test    # gas report (hardhat-gas-reporter, from the toolbox)
npx hardhat node                    # local JSON-RPC node at http://127.0.0.1:8545, chain 31337
npx hardhat console --network localhost
npx hardhat run scripts/foo.js --network localhost
npx hardhat ignition deploy ./ignition/modules/Foo.js --network localhost
npx hardhat clean                   # delete artifacts/ and cache/
```

Without `--network`, commands use the in-process `hardhat` network, which starts empty and
is discarded when the command ends. `--network localhost` talks to a running
`npx hardhat node`.

## Local node

- `npx hardhat node` prints 20 accounts with 10,000 ETH each, from a public test mnemonic.
  The keys are public: use them only locally.
- State lives only while the node runs. After a restart nothing is deployed, so deploy again.
- Only one node can listen on port 8545; a second one fails with `EADDRINUSE`.
- To check a deployment exists: `await ethers.provider.getCode(address)` returns `"0x"`
  when there is no contract at that address.

## Config

```js
require("@nomicfoundation/hardhat-toolbox");

/** @type import('hardhat/config').HardhatUserConfig */
module.exports = {
  solidity: "0.8.24",
};
```

Secrets for a live network go in configuration variables (`npx hardhat vars set NAME`, read
with `vars.get("NAME")`), never in the config file or git.

## Ignition modules

```js
const { buildModule } = require("@nomicfoundation/hardhat-ignition/modules");

module.exports = buildModule("FooModule", (m) => {
  const foo = m.contract("Foo", [/* constructor args */]);
  return { foo };
});
```

Ignition records deployments per chain in `ignition/deployments/chain-<id>/`;
`deployed_addresses.json` lists the addresses. On the in-process `hardhat` network nothing
is recorded.

## The Hardhat runtime (`hre`)

Tests, scripts and the console get the runtime from `require("hardhat")`; in the console
and in `npx hardhat run` scripts, `ethers` and `hre` are also available as globals.

```js
const hre = require("hardhat");
const { ethers, network } = hre;
```

## Network helpers and fixtures

```js
const {
  loadFixture,
  time,
  mine,
  setBalance,
  impersonateAccount,
  takeSnapshot,
} = require("@nomicfoundation/hardhat-toolbox/network-helpers");

// Fixtures: the setup runs once, then each test restores a snapshot of it.
// Use a named function (not an arrow function) so caching works.
async function deployFixture() {
  const [owner, alice] = await ethers.getSigners();
  const foo = await ethers.deployContract("Foo");
  return { foo, owner, alice };
}

it("does something", async function () {
  const { foo, alice } = await loadFixture(deployFixture);
  // ...
});

// Time and blocks
await time.increase(60);              // mine a block 60 s ahead
await time.increaseTo(timestamp);     // mine a block at a timestamp
const now = await time.latest();      // latest block timestamp
await mine(5);                        // mine 5 blocks

// Accounts
await setBalance(address, ethers.parseEther("100"));
await impersonateAccount(address);

// Manual snapshot
const snap = await takeSnapshot();
// ...
await snap.restore();
```

## Workflow

After changing a contract, run `npx hardhat compile`, then the tests. Hardhat compiles
before `test`, `run`, `console` and `ignition deploy` anyway, but a separate compile shows
compiler errors on their own.
