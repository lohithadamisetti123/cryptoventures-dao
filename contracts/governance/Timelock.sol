// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";


/// @title Simple Timelock for CryptoVentures DAO
/// @notice Queues proposal execution with a delay and supports cancellation
contract Timelock is AccessControl, ReentrancyGuard {
    bytes32 public constant GOVERNANCE_ROLE = keccak256("GOVERNANCE_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");

    uint256 public constant GRACE_PERIOD = 14 days;

    struct QueuedProposal {
        bool queued;
        uint256 eta;
    }

    mapping(uint256 => QueuedProposal) public queuedProposals;

    event ProposalQueued(uint256 indexed proposalId, uint256 eta);
    event ProposalCanceled(uint256 indexed proposalId);
    event ProposalExecuted(uint256 indexed proposalId);

    constructor(address admin) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(GUARDIAN_ROLE, admin);
    }

    /// @notice Queue a proposal id with given delay
    function queue(
        uint256 proposalId,
        uint256 delay
    ) external onlyRole(GOVERNANCE_ROLE) {
        require(delay > 0, "Timelock: zero delay");
        uint256 eta = block.timestamp + delay;
        queuedProposals[proposalId] = QueuedProposal({queued: true, eta: eta});
        emit ProposalQueued(proposalId, eta);
    }

    /// @notice Cancel queued proposal in emergencies
    function cancel(uint256 proposalId) external onlyRole(GUARDIAN_ROLE) {
        QueuedProposal storage q = queuedProposals[proposalId];
        require(q.queued, "Timelock: not queued");
        q.queued = false;
        emit ProposalCanceled(proposalId);
    }

    /// @notice Validate that proposal is executable
    function canExecute(uint256 proposalId) public view returns (bool) {
        QueuedProposal memory q = queuedProposals[proposalId];
        if (!q.queued) return false;
        if (block.timestamp < q.eta) return false;
        if (block.timestamp > q.eta + GRACE_PERIOD) return false;
        return true;
    }

    /// @notice Mark proposal executed; governance does actual call
    function markExecuted(
        uint256 proposalId
    ) external onlyRole(GOVERNANCE_ROLE) {
        QueuedProposal storage q = queuedProposals[proposalId];
        require(canExecute(proposalId), "Timelock: not executable");
        q.queued = false;
        emit ProposalExecuted(proposalId);
    }
}
