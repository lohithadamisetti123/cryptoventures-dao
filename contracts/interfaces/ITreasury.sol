// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title ITreasury interface for CryptoVentures DAO
/// @notice Defines functions for treasury interactions from governance
interface ITreasury {
    enum AllocationType {
        HighConviction,
        Experimental,
        Operational
    }

    /// @notice Deposit ETH into treasury
    function deposit() external payable;

    /// @notice Get available funds for a given category
    function getCategoryAvailable(AllocationType aType) external view returns (uint256);

    /// @notice Execute a payout for a given category
    function executePayout(
        AllocationType aType,
        address recipient,
        uint256 amount
    ) external returns (bool);

    /// @notice Total ETH held by the treasury
    function totalTreasuryBalance() external view returns (uint256);
}
