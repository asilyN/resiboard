# ResiBoard

A Mini-dApp for rental agreements. The landlord creates an agreement with a hash of the
lease document. The tenant checks the hash and locks the security deposit in the contract.
At the end of the lease, one party proposes how to split the deposit. The other party
either rejects it (and either side proposes again) or approves it, and the contract pays
both out.

Built with Hardhat 2 (JavaScript project) and Solidity `^0.8.24`. Runs on a local Hardhat
node only; use test accounts, never a real private key or real ETH.

## Functions

| Function | Who may call | What it changes | Returns |
| --- | --- | --- | --- |
| `createAgreement(tenant, documentHash, depositAmount)` | Landlord (any account, becomes the landlord) | Stores a new agreement in `Created` state | New agreement id |
| `signAndDeposit(id, verifiedHash)` + exact deposit as `value` | The agreement's tenant | Locks the deposit; state becomes `Active` | — |
| `proposeSettlement(id, tenantRefund, landlordPayout)` | Landlord or tenant | Stores a pending split (must add up to the deposit) | — |
| `rejectSettlement(id)` | Landlord or tenant (rejects the other's proposal or withdraws their own) | Clears the pending proposal so either side can propose again | — |
| `approveSettlement(id, expectedRefund, expectedPayout)` | The other party | Pays out the split; state becomes `Settled` | — |
| `cancelAgreement(id)` | Landlord, before the deposit | State becomes `Cancelled` | — |
| `getAgreementsOf(account)` | Anyone (free read) | Nothing | Ids where the account is landlord or tenant |

Reads: `agreementCount()`, `agreements(id)`, `getAgreementsOf(account)`.
States: `0` Created, `1` Active, `2` Settled, `3` Cancelled.

Bad input is rejected with custom errors, for example `NotTenant()`, `HashMismatch()`,
`WrongDepositAmount(expected, sent)` and `WrongState(expected, actual)`; the full list is
at the top of `contracts/ResiBoard.sol`.

## Run it

Requires Node.js (LTS).

```shell
npm install
npm run compile
npm test          # runs test/ResiBoard.js (every function and input check)
```

Terminal 1, start the local node (keep it running):

```shell
npm run node
```

Terminal 2, deploy and open the console:

```shell
npm run deploy:local
npm run console
```

The local node resets when it stops, so redeploy every time you restart it. On a fresh
node the contract address is `0x5FbDB2315678afecb367f032d93F642f64180aa3`; use the address
the deploy command prints if it differs.

## Demo (Hardhat console)

```js
const [landlord, tenant] = await ethers.getSigners();
const c = await ethers.getContractAt("ResiBoard", "0x5FbDB2315678afecb367f032d93F642f64180aa3");
const hash = ethers.keccak256(ethers.toUtf8Bytes("lease.pdf"));
const deposit = ethers.parseEther("1");

// 1. Landlord creates the agreement
await c.createAgreement(tenant.address, hash, deposit);
await c.agreementCount();

// 2. Tenant verifies the hash and locks the deposit
await c.connect(tenant).signAndDeposit(1, hash, { value: deposit });
await ethers.provider.getBalance(c.target);   // 1 ETH held by the contract

// 3. Landlord asks to keep everything; tenant rejects it
await c.proposeSettlement(1, 0, deposit);
await c.connect(tenant).rejectSettlement(1);

// Landlord proposes 0.7 back to the tenant, 0.3 to the landlord; tenant approves
await c.proposeSettlement(1, ethers.parseEther("0.7"), ethers.parseEther("0.3"));
await c.connect(tenant).approveSettlement(1, ethers.parseEther("0.7"), ethers.parseEther("0.3"));
(await c.agreements(1)).state;                // 2n = Settled
await ethers.provider.getBalance(c.target);   // 0

// Optional: cancel before a deposit
await c.createAgreement(tenant.address, hash, deposit);
await c.cancelAgreement(2);
(await c.agreements(2)).state;                // 3n = Cancelled

// "My agreements" (free read)
await c.getAgreementsOf(tenant.address);      // [1n, 2n]

// Input checks (each one reverts with a custom error)
await c.connect(tenant).signAndDeposit(2, ethers.ZeroHash, { value: deposit }); // WrongState(0, 3): cancelled
await c.createAgreement(landlord.address, hash, deposit);                       // InvalidTenant()
await c.createAgreement(tenant.address, ethers.ZeroHash, deposit);              // EmptyDocumentHash()
```

## Known limitations

- If the two parties never agree on a split, the deposit stays locked: there is no
  timeout or arbiter yet.
- Payouts are sent directly; if either transfer fails, the whole settlement reverts.
