const { expect } = require("chai");
const { ethers } = require("hardhat");
const { loadFixture } = require("@nomicfoundation/hardhat-toolbox/network-helpers");

describe("ResiBoard", function () {
  const hash = ethers.keccak256(ethers.toUtf8Bytes("lease.pdf"));
  const deposit = ethers.parseEther("1");
  const refund = ethers.parseEther("0.7");
  const payout = ethers.parseEther("0.3");

  // Fresh contract with no agreements
  async function deployFixture() {
    const [landlord, tenant, stranger] = await ethers.getSigners();
    const c = await ethers.deployContract("ResiBoard");
    return { c, landlord, tenant, stranger };
  }

  // Agreement 1 created and the tenant's deposit locked (state Active)
  async function activeFixture() {
    const f = await deployFixture();
    await f.c.createAgreement(f.tenant.address, hash, deposit);
    await f.c.connect(f.tenant).signAndDeposit(1, hash, { value: deposit });
    return f;
  }

  describe("createAgreement", function () {
    it("stores the agreement and emits AgreementCreated", async function () {
      const { c, landlord, tenant } = await loadFixture(deployFixture);
      await expect(c.createAgreement(tenant.address, hash, deposit))
        .to.emit(c, "AgreementCreated")
        .withArgs(1, landlord.address, tenant.address, hash, deposit);

      const ag = await c.agreements(1);
      expect(ag.landlord).to.equal(landlord.address);
      expect(ag.tenant).to.equal(tenant.address);
      expect(ag.depositAmount).to.equal(deposit);
      expect(ag.state).to.equal(0); // Created
      expect(await c.agreementCount()).to.equal(1);
    });

    it("rejects bad input", async function () {
      const { c, landlord, tenant } = await loadFixture(deployFixture);
      await expect(c.createAgreement(landlord.address, hash, deposit))
        .to.be.revertedWithCustomError(c, "InvalidTenant");
      await expect(c.createAgreement(ethers.ZeroAddress, hash, deposit))
        .to.be.revertedWithCustomError(c, "InvalidTenant");
      await expect(c.createAgreement(tenant.address, ethers.ZeroHash, deposit))
        .to.be.revertedWithCustomError(c, "EmptyDocumentHash");
      await expect(c.createAgreement(tenant.address, hash, 0))
        .to.be.revertedWithCustomError(c, "ZeroDeposit");
    });
  });

  describe("signAndDeposit", function () {
    it("locks the deposit and makes the agreement Active", async function () {
      const { c, tenant } = await loadFixture(deployFixture);
      await c.createAgreement(tenant.address, hash, deposit);
      const tx = c.connect(tenant).signAndDeposit(1, hash, { value: deposit });
      await expect(tx).to.emit(c, "DepositLocked").withArgs(1, tenant.address, deposit);
      await expect(tx).to.changeEtherBalances([tenant, c], [-deposit, deposit]);
      expect((await c.agreements(1)).state).to.equal(1); // Active
    });

    it("rejects the wrong caller, hash, amount or state", async function () {
      const { c, tenant, stranger } = await loadFixture(deployFixture);
      await c.createAgreement(tenant.address, hash, deposit);
      await expect(c.connect(tenant).signAndDeposit(99, hash, { value: deposit }))
        .to.be.revertedWithCustomError(c, "AgreementNotFound").withArgs(99);
      await expect(c.connect(stranger).signAndDeposit(1, hash, { value: deposit }))
        .to.be.revertedWithCustomError(c, "NotTenant");
      await expect(c.connect(tenant).signAndDeposit(1, ethers.ZeroHash, { value: deposit }))
        .to.be.revertedWithCustomError(c, "HashMismatch");
      await expect(c.connect(tenant).signAndDeposit(1, hash, { value: 1 }))
        .to.be.revertedWithCustomError(c, "WrongDepositAmount").withArgs(deposit, 1);

      await c.connect(tenant).signAndDeposit(1, hash, { value: deposit });
      await expect(c.connect(tenant).signAndDeposit(1, hash, { value: deposit }))
        .to.be.revertedWithCustomError(c, "WrongState").withArgs(0, 1);
    });
  });

  describe("settlement", function () {
    it("pays out an approved split and settles the agreement", async function () {
      const { c, landlord, tenant } = await loadFixture(activeFixture);
      await expect(c.proposeSettlement(1, refund, payout))
        .to.emit(c, "SettlementProposed")
        .withArgs(1, landlord.address, refund, payout);

      const tx = c.connect(tenant).approveSettlement(1, refund, payout);
      await expect(tx).to.emit(c, "SettlementExecuted").withArgs(1, refund, payout);
      await expect(tx).to.changeEtherBalances([tenant, landlord, c], [refund, payout, -deposit]);
      expect((await c.agreements(1)).state).to.equal(2); // Settled
    });

    it("rejects a split that does not add up, or a non-party", async function () {
      const { c, stranger } = await loadFixture(activeFixture);
      await expect(c.proposeSettlement(1, 1, 1))
        .to.be.revertedWithCustomError(c, "SplitMismatch").withArgs(deposit, 2);
      await expect(c.connect(stranger).proposeSettlement(1, refund, payout))
        .to.be.revertedWithCustomError(c, "NotParty");
    });

    it("does not let the proposer approve their own proposal", async function () {
      const { c } = await loadFixture(activeFixture);
      await c.proposeSettlement(1, refund, payout);
      await expect(c.approveSettlement(1, refund, payout))
        .to.be.revertedWithCustomError(c, "CannotApproveOwnProposal");
    });

    it("blocks approval if the proposal was changed (front-running)", async function () {
      const { c, tenant } = await loadFixture(activeFixture);
      await c.proposeSettlement(1, refund, payout);
      await c.proposeSettlement(1, 0, deposit); // landlord swaps the split
      await expect(c.connect(tenant).approveSettlement(1, refund, payout))
        .to.be.revertedWithCustomError(c, "ProposalChanged");
    });

    it("lets either party reject or withdraw a proposal", async function () {
      const { c, tenant, stranger } = await loadFixture(activeFixture);
      await expect(c.connect(tenant).rejectSettlement(1))
        .to.be.revertedWithCustomError(c, "NoPendingProposal");

      await c.proposeSettlement(1, 0, deposit);
      await expect(c.connect(stranger).rejectSettlement(1))
        .to.be.revertedWithCustomError(c, "NotParty");
      await expect(c.connect(tenant).rejectSettlement(1))
        .to.emit(c, "SettlementRejected")
        .withArgs(1, tenant.address);
      expect((await c.agreements(1)).settlement.isPending).to.equal(false);
      await expect(c.connect(tenant).approveSettlement(1, 0, deposit))
        .to.be.revertedWithCustomError(c, "NoPendingProposal");

      // proposer withdraws their own proposal
      await c.connect(tenant).proposeSettlement(1, deposit, 0);
      await c.connect(tenant).rejectSettlement(1);
      expect((await c.agreements(1)).settlement.isPending).to.equal(false);
    });

    it("cannot settle twice", async function () {
      const { c, tenant } = await loadFixture(activeFixture);
      await c.proposeSettlement(1, refund, payout);
      await c.connect(tenant).approveSettlement(1, refund, payout);
      await expect(c.proposeSettlement(1, refund, payout))
        .to.be.revertedWithCustomError(c, "WrongState").withArgs(1, 2);
    });
  });

  describe("cancelAgreement", function () {
    it("lets only the landlord cancel, and only before the deposit", async function () {
      const { c, tenant } = await loadFixture(deployFixture);
      await c.createAgreement(tenant.address, hash, deposit);
      await expect(c.connect(tenant).cancelAgreement(1))
        .to.be.revertedWithCustomError(c, "NotLandlord");
      await expect(c.cancelAgreement(1)).to.emit(c, "AgreementCancelled").withArgs(1);
      expect((await c.agreements(1)).state).to.equal(3); // Cancelled
      await expect(c.cancelAgreement(1))
        .to.be.revertedWithCustomError(c, "WrongState").withArgs(0, 3);
    });

    it("cannot cancel after the deposit is locked", async function () {
      const { c } = await loadFixture(activeFixture);
      await expect(c.cancelAgreement(1))
        .to.be.revertedWithCustomError(c, "WrongState").withArgs(0, 1);
    });
  });

  describe("getAgreementsOf", function () {
    it("lists the agreements an account belongs to", async function () {
      const { c, landlord, tenant, stranger } = await loadFixture(deployFixture);
      await c.createAgreement(tenant.address, hash, deposit);
      await c.createAgreement(tenant.address, hash, deposit);
      await c.connect(stranger).createAgreement(landlord.address, hash, deposit);
      expect(await c.getAgreementsOf(landlord.address)).to.deep.equal([1n, 2n, 3n]);
      expect(await c.getAgreementsOf(tenant.address)).to.deep.equal([1n, 2n]);
      expect(await c.getAgreementsOf(stranger.address)).to.deep.equal([3n]);
    });
  });
});
