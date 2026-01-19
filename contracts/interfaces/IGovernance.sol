// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title IGovernance
/// @notice Interface for CryptoVentures DAO governance
interface IGovernance {
    enum ProposalType {
        HighConviction,
        Experimental,
        Operational
    }

    enum ProposalState {
        Pending,
        Active,
        Defeated,
        Queued,
        Executed,
        Canceled
    }

    /// @notice Create a proposal
    function propose(
        ProposalType pType,
        address recipient,
        uint256 amount,
        string calldata description
    ) external returns (uint256);

    /// @notice Cast vote on a proposal
    /// @param proposalId Proposal identifier
    /// @param support 0 = against, 1 = for, 2 = abstain
    function castVote(uint256 proposalId, uint8 support) external;

    /// @notice Delegate voting power to another member
    function delegate(address delegatee) external;

    /// @notice Queue an approved proposal to timelock
    function queue(uint256 proposalId) external;

    /// @notice Execute a queued proposal after timelock
    function execute(uint256 proposalId) external;

    /// @notice Cancel a queued proposal (guardian)
    function cancel(uint256 proposalId) external;

    /// @notice Get current state of a proposal
    function getProposalState(uint256 proposalId) external view returns (ProposalState);

    /// @notice Get current voting power of a member
    function getVotingPower(address member) external view returns (uint256);
}
