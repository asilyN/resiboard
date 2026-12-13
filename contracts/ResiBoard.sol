// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

contract ResiBoard {
    enum AgreementState {
        Created,      // Landlord created agreement, waiting for tenant deposit
        Active,       // Tenant signed & deposited funds into escrow
        Settled,      // Mutual settlement approved and funds distributed
        Cancelled     // Landlord cancelled before tenant deposited
    }

    struct SettlementProposal {
        uint256 tenantRefund;
        uint256 landlordPayout;
        address proposedBy;
        bool isPending;
    }

    struct Agreement {
        uint256 id;
        address payable landlord;
        address payable tenant;
        bytes32 documentHash;      // Cryptographic hash of the rental contract
        uint256 depositAmount;     // Required security deposit in Wei
        AgreementState state;
        SettlementProposal settlement;
    }

    uint256 public agreementCount;
    mapping(uint256 => Agreement) public agreements;

    event AgreementCreated(uint256 indexed id, address indexed landlord, address indexed tenant, bytes32 documentHash, uint256 depositAmount);
    event DepositLocked(uint256 indexed id, address indexed tenant, uint256 amount);
    event SettlementProposed(uint256 indexed id, address indexed proposedBy, uint256 tenantRefund, uint256 landlordPayout);
    event SettlementExecuted(uint256 indexed id, uint256 tenantRefund, uint256 landlordPayout);
    event AgreementCancelled(uint256 indexed id);

    // 1. Digital Rental Agreement Creation
    function createAgreement(
        address payable _tenant,
        bytes32 _documentHash,
        uint256 _depositAmount
    ) external returns (uint256) {
        require(_tenant != address(0) && _tenant != msg.sender, "Invalid tenant address");
        require(_documentHash != bytes32(0), "Document hash required");
        require(_depositAmount > 0, "Deposit must be greater than zero");

        agreementCount++;
        Agreement storage newAgreement = agreements[agreementCount];
        newAgreement.id = agreementCount;
        newAgreement.landlord = payable(msg.sender);
        newAgreement.tenant = _tenant;
        newAgreement.documentHash = _documentHash;
        newAgreement.depositAmount = _depositAmount;
        newAgreement.state = AgreementState.Created;

        emit AgreementCreated(agreementCount, msg.sender, _tenant, _documentHash, _depositAmount);
        return agreementCount;
    }

    // 2. Tenant Verifies Hash & Locks Security Deposit in Escrow
    function signAndDeposit(uint256 _id, bytes32 _verifiedHash) external payable {
        Agreement storage ag = agreements[_id];
        require(ag.id != 0, "Agreement does not exist");
        require(msg.sender == ag.tenant, "Only assigned tenant can deposit");
        require(ag.state == AgreementState.Created, "Agreement not open for deposit");
        require(_verifiedHash == ag.documentHash, "Document hash mismatch: contract altered");
        require(msg.value == ag.depositAmount, "Exact deposit amount required");

        ag.state = AgreementState.Active;
        emit DepositLocked(_id, msg.sender, msg.value);
    }

    // 3a. Either Party Proposes Deposit Settlement Split
    function proposeSettlement(
        uint256 _id,
        uint256 _tenantRefund,
        uint256 _landlordPayout
    ) external {
        Agreement storage ag = agreements[_id];
        require(ag.state == AgreementState.Active, "Agreement is not active");
        require(msg.sender == ag.landlord || msg.sender == ag.tenant, "Unauthorized party");
        require(_tenantRefund + _landlordPayout == ag.depositAmount, "Split must equal total deposit");

        ag.settlement = SettlementProposal({
            tenantRefund: _tenantRefund,
            landlordPayout: _landlordPayout,
            proposedBy: msg.sender,
            isPending: true
        });

        emit SettlementProposed(_id, msg.sender, _tenantRefund, _landlordPayout);
    }

    // 3b. Counterparty Approves Settlement & Triggers Automatic Payout
    function approveSettlement(uint256 _id) external {
        Agreement storage ag = agreements[_id];
        require(ag.state == AgreementState.Active, "Agreement is not active");
        require(ag.settlement.isPending, "No pending settlement proposal");
        require(msg.sender == ag.landlord || msg.sender == ag.tenant, "Unauthorized party");
        require(msg.sender != ag.settlement.proposedBy, "Proposer cannot approve own proposal");

        uint256 refund = ag.settlement.tenantRefund;
        uint256 payout = ag.settlement.landlordPayout;

        // Update state before transferring ETH (prevents reentrancy)
        ag.state = AgreementState.Settled;
        ag.settlement.isPending = false;

        if (refund > 0) {
            (bool sentTenant, ) = ag.tenant.call{value: refund}("");
            require(sentTenant, "Failed to transfer refund to tenant");
        }
        if (payout > 0) {
            (bool sentLandlord, ) = ag.landlord.call{value: payout}("");
            require(sentLandlord, "Failed to transfer payout to landlord");
        }

        emit SettlementExecuted(_id, refund, payout);
    }

    // Optional: Landlord can cancel if tenant hasn't deposited yet
    function cancelAgreement(uint256 _id) external {
        Agreement storage ag = agreements[_id];
        require(msg.sender == ag.landlord, "Only landlord can cancel");
        require(ag.state == AgreementState.Created, "Cannot cancel active or settled agreement");

        ag.state = AgreementState.Cancelled;
        emit AgreementCancelled(_id);
    }
}