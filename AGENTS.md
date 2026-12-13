# ResiBoard: Hardhat 2 (JavaScript) project

Mini-dApp for a university lab (Part 1: contract + local deployment). Rental agreements with
a hashed lease document and a security deposit held in escrow. Local Hardhat node only;
use Hardhat's test accounts, never a real key or real ETH.

## Project layout

```text
contracts/ResiBoard.sol         The contract (Solidity ^0.8.24, custom errors)
test/ResiBoard.js               Mocha/Chai tests (hardhat-toolbox, ethers v6)
ignition/modules/ResiBoard.js   Hardhat Ignition deployment module
docs/                           Architecture sketch (SVG source + PNG)
hardhat.config.js
```

## Commands

```text
npm run compile        npx hardhat compile
npm test               npx hardhat test
npm run node           npx hardhat node (keep running)
npm run deploy:local   Ignition deploy to --network localhost
npm run console        npx hardhat console --network localhost
```

## Working in this project

- This is Hardhat 2 with `@nomicfoundation/hardhat-toolbox` (ethers + Chai matchers), in
  CommonJS JavaScript. Do not use Hardhat 3 APIs (`network.create()`, viem toolbox,
  `node:test`, TypeScript config).
- Keep the README function table, the demo script and `docs/architecture.svg` in step with
  the contract: the lab grades whether the documentation matches the contract.
- Run `npm test` after any contract change.

## Docs

- Hardhat 2: <https://v2.hardhat.org/hardhat-runner/docs/getting-started>
- Hardhat Ignition: <https://hardhat.org/ignition/docs/getting-started>
- ethers v6: <https://docs.ethers.org/v6/>
