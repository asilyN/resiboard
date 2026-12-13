import { expect } from "chai";
import hre from "hardhat";

describe("ResiBoard Escrow & Agreement Flow", function () {
  it("Should create agreement, lock deposit, and settle mutually", async function () {
    const { ethers } = await hre.network.connect();
    const [landlord, tenant] = await ethers.getSigners();

    const resiBoard = (await ethers.deployContract("ResiBoard")) as any;

    const docHash = ethers.keccak256(
      ethers.toUtf8Bytes("Room 101 Lease Agreement PDF"),
    );
    const deposit = ethers.parseEther("1.0");

    // 1. Landlord creates agreement
    await resiBoard
      .connect(landlord)
      .createAgreement(tenant.address, docHash, deposit);

    // 2. Tenant verifies hash and deposits 1 ETH
    await resiBoard
      .connect(tenant)
      .signAndDeposit(1, docHash, { value: deposit });
    expect(
      await ethers.provider.getBalance(await resiBoard.getAddress()),
    ).to.equal(deposit);

    // 3. Landlord proposes 0.8 ETH refund to tenant, 0.2 ETH deduction for damages
    const refund = ethers.parseEther("0.8");
    const deduction = ethers.parseEther("0.2");
    await resiBoard.connect(landlord).proposeSettlement(1, refund, deduction);

    // 4. Tenant approves settlement
    await resiBoard.connect(tenant).approveSettlement(1);
    expect(
      await ethers.provider.getBalance(await resiBoard.getAddress()),
    ).to.equal(0n);
  });
});