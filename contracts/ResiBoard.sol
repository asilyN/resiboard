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
        uint256 tenantRefund; // Amount of deposit to refund to tenant
        uint256 landlordPayout; // Amount of deposit to pay out to landlord
        address proposedBy; // Address of the party who proposed the settlement
        bool isPending; // True if the proposal is still pending approval, false if rejected or executed
    }

    struct Agreement {
        uint256 id; // Unique identifier for the agreement
        address payable landlord; // Address of the landlord (creator of the agreement)
        address payable tenant; // Address of the tenant (who will sign and deposit)
        bytes32 documentHash;      // Cryptographic hash of the rental contract
        uint256 depositAmount;     // Required security deposit in Wei
        AgreementState state; // Current state of the agreement
        SettlementProposal settlement; // Current settlement proposal, if any
    }

    uint256 public agreementCount;
    mapping(uint256 => Agreement) public agreements;
    // Agreement ids per account (as landlord or tenant), for "my agreements"
    mapping(address => uint256[]) private agreementIdsOf;

    // Custom errors: cheaper than require strings, and can carry values
    error InvalidTenant();
    error EmptyDocumentHash(); 
    error ZeroDeposit();
    error AgreementNotFound(uint256 id);
    error NotTenant();
    error NotLandlord();
    error NotParty();
    error WrongState(AgreementState expected, AgreementState actual);
    error HashMismatch();
    error WrongDepositAmount(uint256 expected, uint256 sent);
    error SplitMismatch(uint256 deposit, uint256 splitTotal);
    error NoPendingProposal();
    error CannotApproveOwnProposal();
    error ProposalChanged();
    error TransferFailed(address to);

    event AgreementCreated(uint256 indexed id, address indexed landlord, address indexed tenant, bytes32 documentHash, uint256 depositAmount);
    event DepositLocked(uint256 indexed id, address indexed tenant, uint256 amount);
    event SettlementProposed(uint256 indexed id, address indexed proposedBy, uint256 tenantRefund, uint256 landlordPayout);
    event SettlementRejected(uint256 indexed id, address indexed rejectedBy);
    event SettlementExecuted(uint256 indexed id, uint256 tenantRefund, uint256 landlordPayout);
    event AgreementCancelled(uint256 indexed id);

    // 1. Digital Rental Agreement Creation
    function createAgreement(
        address payable _tenant,
        bytes32 _documentHash,
        uint256 _depositAmount
    ) external returns (uint256) {
        if (_tenant == address(0) || _tenant == msg.sender) revert InvalidTenant(); 
        if (_documentHash == bytes32(0)) revert EmptyDocumentHash(); 
        if (_depositAmount == 0) revert ZeroDeposit(); 

        agreementCount++;
        Agreement storage newAgreement = agreements[agreementCount];
        newAgreement.id = agreementCount;
        newAgreement.landlord = payable(msg.sender);
        newAgreement.tenant = _tenant;
        newAgreement.documentHash = _documentHash;
        newAgreement.depositAmount = _depositAmount;
        newAgreement.state = AgreementState.Created;

        agreementIdsOf[msg.sender].push(agreementCount);  
        agreementIdsOf[_tenant].push(agreementCount); 

        emit AgreementCreated(agreementCount, msg.sender, _tenant, _documentHash, _depositAmount);
        return agreementCount;
    }

    // 2. Tenant Verifies Hash & Locks Security Deposit in Escrow
    function signAndDeposit(uint256 _id, bytes32 _verifiedHash) external payable {
        Agreement storage ag = _getAgreement(_id);
        if (msg.sender != ag.tenant) revert NotTenant();
        _requireState(ag, AgreementState.Created);
        if (_verifiedHash != ag.documentHash) revert HashMismatch();
        if (msg.value != ag.depositAmount) revert WrongDepositAmount(ag.depositAmount, msg.value);

        ag.state = AgreementState.Active;
        emit DepositLocked(_id, msg.sender, msg.value);
    }

    // 3a. Either Party Proposes Deposit Settlement Split
    function proposeSettlement(
        uint256 _id,
        uint256 _tenantRefund,
        uint256 _landlordPayout
    ) external {
        Agreement storage ag = _getAgreement(_id);
        _requireState(ag, AgreementState.Active); 
        _requireParty(ag);
        if (_tenantRefund + _landlordPayout != ag.depositAmount) { 
            revert SplitMismatch(ag.depositAmount, _tenantRefund + _landlordPayout);
        }

        ag.settlement = SettlementProposal({
            tenantRefund: _tenantRefund,
            landlordPayout: _landlordPayout,
            proposedBy: msg.sender,
            isPending: true
        });

        emit SettlementProposed(_id, msg.sender, _tenantRefund, _landlordPayout);
    }

    // 3b. Either party clears the pending proposal: the other party rejects it,
    // or the proposer withdraws it. Either side can then propose again.
    function rejectSettlement(uint256 _id) external {
        Agreement storage ag = _getAgreement(_id);
        _requireState(ag, AgreementState.Active);
        _requireParty(ag);
        if (!ag.settlement.isPending) revert NoPendingProposal();

        delete ag.settlement;
        emit SettlementRejected(_id, msg.sender);
    }

    // 3c. Counterparty Approves Settlement & Triggers Automatic Payout
    // The approver passes the split they saw, so the proposer cannot swap in
    // a different split while the approval transaction is pending.
    function approveSettlement(
        uint256 _id,
        uint256 _expectedRefund,
        uint256 _expectedPayout
    ) external {
        Agreement storage ag = _getAgreement(_id);
        _requireState(ag, AgreementState.Active);
        if (!ag.settlement.isPending) revert NoPendingProposal();
        _requireParty(ag);
        if (msg.sender == ag.settlement.proposedBy) revert CannotApproveOwnProposal();
        if (
            ag.settlement.tenantRefund != _expectedRefund ||
            ag.settlement.landlordPayout != _expectedPayout
        ) revert ProposalChanged();

        uint256 refund = ag.settlement.tenantRefund;
        uint256 payout = ag.settlement.landlordPayout;

        // Update state before transferring ETH (prevents reentrancy)
        ag.state = AgreementState.Settled;
        ag.settlement.isPending = false;

        if (refund > 0) {
            (bool sentTenant, ) = ag.tenant.call{value: refund}("");
            if (!sentTenant) revert TransferFailed(ag.tenant);
        }
        if (payout > 0) {
            (bool sentLandlord, ) = ag.landlord.call{value: payout}("");
            if (!sentLandlord) revert TransferFailed(ag.landlord);
        }

        emit SettlementExecuted(_id, refund, payout);
    }

    // Optional: Landlord can cancel if tenant hasn't deposited yet
    function cancelAgreement(uint256 _id) external {
        Agreement storage ag = _getAgreement(_id);
        if (msg.sender != ag.landlord) revert NotLandlord();
        _requireState(ag, AgreementState.Created);

        ag.state = AgreementState.Cancelled;
        emit AgreementCancelled(_id);
    }

    // Read-only: ids of every agreement where _account is landlord or tenant (free to call)
    function getAgreementsOf(address _account) external view returns (uint256[] memory) {
        return agreementIdsOf[_account];
    }

    // Internal helpers (not callable from outside)
    function _getAgreement(uint256 _id) private view returns (Agreement storage ag) {
        ag = agreements[_id];
        if (ag.id == 0) revert AgreementNotFound(_id);
    }

    function _requireState(Agreement storage ag, AgreementState expected) private view {
        if (ag.state != expected) revert WrongState(expected, ag.state);
    }

    function _requireParty(Agreement storage ag) private view {
        if (msg.sender != ag.landlord && msg.sender != ag.tenant) revert NotParty();
    }
}
