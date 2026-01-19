// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";
import "../interfaces/ITreasury.sol";
import "../interfaces/IGovernance.sol";
import "./VotingPowerCalculator.sol";
import "./Timelock.sol";

/// @title CryptoVentures DAO Governance
/// @notice Manages proposals, voting, delegation, and time-locked execution
contract DAOGovernance is
    IGovernance,
    ReentrancyGuard,
    Pausable,
    AccessControl
{
    using VotingPowerCalculator for uint256;

    bytes32 public constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");

    struct Receipt {
        bool hasVoted;
        uint8 support; // 0=against,1=for,2=abstain
        uint256 votes;
    }

    struct MemberStake {
        uint256 amount;
        address delegate;
        uint256 delegatedPower;
    }

    struct Proposal {
        uint256 id;
        address proposer;
        ProposalType proposalType;
        address recipient;
        uint256 amount;
        string description;
        uint256 startBlock;
        uint256 endBlock;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 abstainVotes;
        ProposalState state;
        uint256 eta;
        uint256 totalVotingPowerSnapshot;
        mapping(address => Receipt) receipts;
    }

    ITreasury public immutable treasury;
    Timelock public immutable timelock;

    uint256 public constant VOTING_DELAY = 1;
    uint256 public constant VOTING_PERIOD = 40;

    uint256 public minProposalPower;

    struct GovernanceParams {
        uint256 approvalThreshold;
        uint256 quorumThreshold;
        uint256 timelockDuration;
    }

    mapping(ProposalType => GovernanceParams) public governanceParams;
    uint256 public proposalCount;
    mapping(uint256 => Proposal) private _proposals;
    mapping(address => MemberStake) public members;

    event ProposalCreated(
        uint256 indexed proposalId,
        address indexed proposer,
        ProposalType proposalType,
        uint256 amount,
        address indexed recipient
    );
    event VoteCast(
        uint256 indexed proposalId,
        address indexed voter,
        uint8 support,
        uint256 weight
    );
    event DelegationChanged(
        address indexed delegator,
        address indexed fromDelegate,
        address indexed toDelegate
    );
    event ProposalQueued(uint256 indexed proposalId, uint256 eta);
    event ProposalExecuted(uint256 indexed proposalId);
    event ProposalCanceled(uint256 indexed proposalId);

    constructor(
        address admin,
        ITreasury _treasury,
        Timelock _timelock,
        uint256 _minProposalPower
    ) {
        _grantRole(DEFAULT_ADMIN_ROLE, admin);
        _grantRole(GUARDIAN_ROLE, admin);
        treasury = _treasury;
        timelock = _timelock;
        minProposalPower = _minProposalPower;

        governanceParams[ProposalType.HighConviction] = GovernanceParams({
            approvalThreshold: 60,
            quorumThreshold: 40,
            timelockDuration: 7 days
        });
        governanceParams[ProposalType.Experimental] = GovernanceParams({
            approvalThreshold: 50,
            quorumThreshold: 25,
            timelockDuration: 3 days
        });
        governanceParams[ProposalType.Operational] = GovernanceParams({
            approvalThreshold: 50,
            quorumThreshold: 15,
            timelockDuration: 1 days
        });
    }

    // -------- Stake --------

    function deposit() external payable nonReentrant whenNotPaused {
        require(msg.value > 0, "Gov: zero deposit");
        MemberStake storage m = members[msg.sender];
        m.amount += msg.value;
        treasury.deposit{value: msg.value}();
    }

    function rawStake(address member) public view returns (uint256) {
        return members[member].amount;
    }

    function getVotingPower(address member) public view override returns (uint256) {
        MemberStake storage m = members[member];
        uint256 ownPower = m.amount.votingPowerFromStake();
        return ownPower + m.delegatedPower;
    }

    // -------- Delegation --------

    function delegate(address delegatee) external override whenNotPaused {
        require(delegatee != address(0), "Gov: zero delegate");
        require(delegatee != msg.sender, "Gov: self delegate not allowed");

        MemberStake storage delegator = members[msg.sender];
        address currentDelegate = delegator.delegate;

        uint256 power = delegator.amount.votingPowerFromStake();

        if (currentDelegate != address(0)) {
            members[currentDelegate].delegatedPower -= power;
        }

        delegator.delegate = delegatee;
        members[delegatee].delegatedPower += power;

        emit DelegationChanged(msg.sender, currentDelegate, delegatee);
    }

    function undelegate() external whenNotPaused {
        MemberStake storage delegator = members[msg.sender];
        address currentDelegate = delegator.delegate;
        require(currentDelegate != address(0), "Gov: no delegate");

        uint256 power = delegator.amount.votingPowerFromStake();
        members[currentDelegate].delegatedPower -= power;
        delegator.delegate = address(0);

        emit DelegationChanged(msg.sender, currentDelegate, address(0));
    }

    // -------- Proposals --------

    function propose(
        ProposalType pType,
        address recipient,
        uint256 amount,
        string calldata description
    ) external override whenNotPaused returns (uint256) {
        require(recipient != address(0), "Gov: zero recipient");
        require(amount > 0, "Gov: zero amount");

        uint256 power = getVotingPower(msg.sender);
        require(power >= minProposalPower, "Gov: insufficient power to propose");

        ITreasury.AllocationType aType = _mapProposalTypeToAllocation(pType);
        require(
            treasury.getCategoryAvailable(aType) >= amount,
            "Gov: exceeds category funds"
        );

        proposalCount += 1;
        uint256 proposalId = proposalCount;

        Proposal storage p = _proposals[proposalId];
        p.id = proposalId;
        p.proposer = msg.sender;
        p.proposalType = pType;
        p.recipient = recipient;
        p.amount = amount;
        p.description = description;
        p.startBlock = block.number + VOTING_DELAY;
        p.endBlock = p.startBlock + VOTING_PERIOD;
        p.state = ProposalState.Pending;
        p.totalVotingPowerSnapshot = _totalActiveVotingPower();

        emit ProposalCreated(proposalId, msg.sender, pType, amount, recipient);
        return proposalId;
    }

    function getProposalState(
        uint256 proposalId
    ) public view override returns (ProposalState) {
        Proposal storage p = _proposals[proposalId];
        if (p.id == 0) {
            return ProposalState.Defeated;
        }

        if (p.state == ProposalState.Executed || p.state == ProposalState.Canceled) {
            return p.state;
        }

        if (block.number < p.startBlock) {
            return ProposalState.Pending;
        }

        if (block.number <= p.endBlock) {
            return ProposalState.Active;
        }

        if (!_quorumReached(p) || !_approvalReached(p)) {
            return ProposalState.Defeated;
        }

        if (p.eta == 0) {
            return ProposalState.Queued;
        }

        return p.state;
    }

    // -------- Voting --------

    function castVote(
        uint256 proposalId,
        uint8 support
    ) external override whenNotPaused {
        require(support <= 2, "Gov: invalid support");

        Proposal storage p = _proposals[proposalId];
        require(p.id != 0, "Gov: invalid proposal");
        ProposalState currentState = getProposalState(proposalId);
        require(currentState == ProposalState.Active, "Gov: voting not active");

        Receipt storage receipt = p.receipts[msg.sender];
        require(!receipt.hasVoted, "Gov: already voted");

        uint256 votingPower = getVotingPower(msg.sender);
        require(votingPower > 0, "Gov: no voting power");

        receipt.hasVoted = true;
        receipt.support = support;
        receipt.votes = votingPower;

        if (support == 0) {
            p.againstVotes += votingPower;
        } else if (support == 1) {
            p.forVotes += votingPower;
        } else {
            p.abstainVotes += votingPower;
        }

        emit VoteCast(proposalId, msg.sender, support, votingPower);
    }

    function getReceipt(
        uint256 proposalId,
        address voter
    ) external view returns (Receipt memory) {
        Proposal storage p = _proposals[proposalId];
        return p.receipts[voter];
    }

    // -------- Queue / execute / cancel --------

    function queue(uint256 proposalId) external override whenNotPaused {
        Proposal storage p = _proposals[proposalId];
        require(p.id != 0, "Gov: invalid proposal");

        ProposalState currentState = getProposalState(proposalId);
        require(currentState == ProposalState.Queued, "Gov: not successful");
        require(p.eta == 0, "Gov: already queued");

        GovernanceParams memory params = governanceParams[p.proposalType];
        uint256 delay = params.timelockDuration;

        timelock.queue(proposalId, delay);

        uint256 eta = block.timestamp + delay;
        p.eta = eta;
        p.state = ProposalState.Queued;

        emit ProposalQueued(proposalId, p.eta);
    }

    function execute(
        uint256 proposalId
    ) external override nonReentrant whenNotPaused onlyRole(EXECUTOR_ROLE) {
        Proposal storage p = _proposals[proposalId];
        require(p.id != 0, "Gov: invalid proposal");
        require(p.state == ProposalState.Queued, "Gov: not queued");
        require(p.eta != 0, "Gov: no eta");
        require(timelock.canExecute(proposalId), "Gov: timelock not ready");

        timelock.markExecuted(proposalId);

        ITreasury.AllocationType aType = _mapProposalTypeToAllocation(
            p.proposalType
        );
        bool success = treasury.executePayout(aType, p.recipient, p.amount);
        require(success, "Gov: treasury payout failed");

        p.state = ProposalState.Executed;

        emit ProposalExecuted(proposalId);
    }

    function cancel(uint256 proposalId) external override onlyRole(GUARDIAN_ROLE) {
        Proposal storage p = _proposals[proposalId];
        require(p.id != 0, "Gov: invalid proposal");
        require(p.state == ProposalState.Queued, "Gov: not queued");

        timelock.cancel(proposalId);
        p.state = ProposalState.Canceled;

        emit ProposalCanceled(proposalId);
    }

    // -------- Admin --------

    function pause() external onlyRole(GUARDIAN_ROLE) {
        _pause();
    }

    function unpause() external onlyRole(GUARDIAN_ROLE) {
        _unpause();
    }

    function setGovernanceParams(
        ProposalType pType,
        uint256 approvalThreshold,
        uint256 quorumThreshold,
        uint256 timelockDuration
    ) external onlyRole(DEFAULT_ADMIN_ROLE) {
        require(approvalThreshold <= 100, "Gov: invalid approval");
        require(quorumThreshold <= 100, "Gov: invalid quorum");
        governanceParams[pType] = GovernanceParams({
            approvalThreshold: approvalThreshold,
            quorumThreshold: quorumThreshold,
            timelockDuration: timelockDuration
        });
    }

    function _mapProposalTypeToAllocation(
        ProposalType pType
    ) internal pure returns (ITreasury.AllocationType) {
        if (pType == ProposalType.HighConviction) {
            return ITreasury.AllocationType.HighConviction;
        } else if (pType == ProposalType.Experimental) {
            return ITreasury.AllocationType.Experimental;
        } else {
            return ITreasury.AllocationType.Operational;
        }
    }

    function _totalActiveVotingPower() internal view returns (uint256 total) {
        uint256 bal = treasury.totalTreasuryBalance();
        total = bal.votingPowerFromStake();
    }

    function _quorumReached(Proposal storage p) internal view returns (bool) {
        GovernanceParams memory params = governanceParams[p.proposalType];
        uint256 totalVotes = p.forVotes + p.againstVotes + p.abstainVotes;
        if (p.totalVotingPowerSnapshot == 0) {
            return totalVotes > 0;
        }
        uint256 quorumRequired = (p.totalVotingPowerSnapshot * params.quorumThreshold) /
            100;
        return totalVotes >= quorumRequired;
    }

    function _approvalReached(Proposal storage p) internal view returns (bool) {
        GovernanceParams memory params = governanceParams[p.proposalType];
        uint256 yes = p.forVotes;
        uint256 total = p.forVotes + p.againstVotes;
        if (total == 0) {
            return false;
        }
        uint256 approval = (yes * 100) / total;
        return approval >= params.approvalThreshold;
    }
}
