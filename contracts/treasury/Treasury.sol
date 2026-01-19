// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

import "@openzeppelin/contracts/access/AccessControl.sol";
import "../interfaces/ITreasury.sol";

/// @title CryptoVentures Treasury
/// @notice Manages categorized funds and controlled payouts
contract Treasury is ITreasury, ReentrancyGuard, Pausable, AccessControl {
    bytes32 public constant GOVERNANCE_ROLE = keccak256("GOVERNANCE_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");

    struct TreasuryAllocation {
        uint256 totalAllocated;
        uint256 spent;
        uint256 approvalThreshold; // percent
        uint256 quorumThreshold;   // percent
        uint256 timelockDuration;  // seconds
    }

    mapping(AllocationType => TreasuryAllocation) public allocations;

    event Deposited(address indexed from, uint256 amount);
    event AllocationConfigured(
        AllocationType indexed aType,
        uint256 totalAllocated,
        uint256 approvalThreshold,
        uint256 quorumThreshold,
        uint256 timelockDuration
    );
    event PayoutExecuted(
        AllocationType indexed aType,
        address indexed recipient,
        uint256 amount
    );

    constructor(address admin) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(GUARDIAN_ROLE, admin);
    }

    /// @notice Deposit ETH into treasury; allocations are configured separately
    function deposit() external payable override nonReentrant whenNotPaused {
        require(msg.value > 0, "Treasury: zero deposit");
        emit Deposited(msg.sender, msg.value);
    }

    /// @notice Configure allocation category
    function configureAllocation(
        AllocationType aType,
        uint256 totalAllocated,
        uint256 approvalThreshold,
        uint256 quorumThreshold,
        uint256 timelockDuration
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(approvalThreshold <= 100, "Treasury: invalid approval");
        require(quorumThreshold <= 100, "Treasury: invalid quorum");
        allocations[aType] = TreasuryAllocation({
            totalAllocated: totalAllocated,
            spent: allocations[aType].spent,
            approvalThreshold: approvalThreshold,
            quorumThreshold: quorumThreshold,
            timelockDuration: timelockDuration
        });
        emit AllocationConfigured(
            aType,
            totalAllocated,
            approvalThreshold,
            quorumThreshold,
            timelockDuration
        );
    }

    /// @notice Available balance per category
    function getCategoryAvailable(
        AllocationType aType
    ) public view override returns (uint256) {
        TreasuryAllocation storage alloc = allocations[aType];
        if (alloc.totalAllocated <= alloc.spent) {
            return 0;
        }
        return alloc.totalAllocated - alloc.spent;
    }

    /// @notice Total ETH held by treasury
    function totalTreasuryBalance() public view override returns (uint256) {
        return address(this).balance;
    }

    /// @notice Execute a payout called only by governance
    function executePayout(
        AllocationType aType,
        address recipient,
        uint256 amount
    ) external override nonReentrant whenNotPaused onlyRole(GOVERNANCE_ROLE) returns (bool) {
        require(recipient != address(0), "Treasury: zero recipient");
        require(amount > 0, "Treasury: zero amount");

        TreasuryAllocation storage alloc = allocations[aType];
        uint256 available = getCategoryAvailable(aType);
        require(available >= amount, "Treasury: insufficient category funds");
        require(address(this).balance >= amount, "Treasury: insufficient ETH");

        alloc.spent += amount;

        (bool success, ) = recipient.call{value: amount}("");
        require(success, "Treasury: transfer failed");

        emit PayoutExecuted(aType, recipient, amount);
        return true;
    }

    /// @notice Pause in emergencies
    function pause() external onlyRole(GUARDIAN_ROLE) {
        _pause();
    }

    /// @notice Unpause after issue resolution
    function unpause() external onlyRole(GUARDIAN_ROLE) {
        _unpause();
    }

    receive() external payable {
        emit Deposited(msg.sender, msg.value);
    }
}
