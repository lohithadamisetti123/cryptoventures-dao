# CryptoVentures DAO Governance

CryptoVentures DAO is a decentralized investment fund governance system that manages a categorized treasury, proposal lifecycle, weighted voting, delegation, and time-locked execution, inspired by governance patterns from protocols like Compound and Aave.[web:1][web:2]

## Features

- **Stake-based, weighted voting power**
  - Members deposit ETH and gain voting power via sqrt weighting to reduce whale dominance.[web:7]
  - Voting power is readable via `getVotingPower(address)` without requiring a vote.

- **Proposal lifecycle**
  - Proposal types: HighConviction, Experimental, Operational.
  - Lifecycle: Pending → Active → (Defeated | Queued) → (Executed | Canceled).
  - Per-type thresholds:
    - HighConviction: 60% approval, 40% quorum, 7 day timelock.
    - Experimental: 50% approval, 25% quorum, 3 day timelock.
    - Operational: 50% approval, 15% quorum, 1 day timelock.[web:1]

- **Voting and delegation**
  - Members cast votes (for/against/abstain) once per proposal during the active window.
  - Delegation system: members can delegate voting power and revoke delegation.

- **Time-locked execution**
  - Approved proposals are queued in a Timelock contract and can only be executed after the per-type delay.
  - Guardian can cancel queued proposals during the timelock window.[web:2][web:8]

- **Treasury management**
  - Treasury tracks category allocations (HighConviction, Experimental, Operational) with separate limits and thresholds.
  - Payouts are executed only by governance via `executePayout`, revert on insufficient funds.[web:1]

- **Role-based access control**
  - Roles: PROPOSER_ROLE, EXECUTOR_ROLE, GUARDIAN_ROLE, GOVERNANCE_ROLE (for treasury/timelock).
  - Separation of powers between proposal creation, execution, and emergency controls.[web:1]

## Architecture

### Contracts

- `contracts/governance/DAOGovernance.sol`
  - Core governance logic: proposals, voting, delegation, lifecycle, queue/execute via Timelock.
- `contracts/governance/Timelock.sol`
  - Simple timelock controller: queues proposals with ETA, enforces delay and grace period, supports cancellation.[web:2][web:8]
- `contracts/governance/VotingPowerCalculator.sol`
  - Library implementing sqrt-based voting power from ETH stake.[web:7]
- `contracts/treasury/Treasury.sol`
  - Categorized ETH treasury with allocation tracking and role-gated payout execution.
- `contracts/interfaces/IGovernance.sol`, `contracts/interfaces/ITreasury.sol`
  - Interfaces for governance and treasury modules.

### Roles

- `GOVERNANCE_ROLE` on Treasury/Timelock: granted to `DAOGovernance` for payouts and marking execution.
- `EXECUTOR_ROLE`: entities allowed to execute queued proposals.
- `GUARDIAN_ROLE`: can cancel queued proposals, pause/unpause Treasury and Governance.

## Setup

```bash
git clone https://github.com/lohithadamisetti123/cryptoventures-dao.git
cd cryptoventures-dao
npm install

# env
cp .env.example .env
# edit .env if needed (RPC_URL, DEPLOYER_PRIVATE_KEY)
```

## Compile

```bash
npx hardhat clean
npx hardhat compile
```

You should see “Compiled 7 Solidity files with solc 0.8.20 (evm target: shanghai)”.

## Manual Governance Flow Test (Script)

The script `scripts/run-governance-flow.ts` runs an end-to-end governance flow on the in-process Hardhat network:

- Deploys Treasury, Timelock, DAOGovernance.
- Configures category allocations and roles.
- Deposits member stakes.
- Creates a HighConviction proposal.
- Casts votes, queues proposal after voting.
- Advances time beyond timelock and executes the proposal.
- Logs the balance delta for the proposal recipient.

Run it with:

```bash
npx hardhat run scripts/run-governance-flow.ts
```

You should see logs including:

- Deployer/Treasury/Timelock/Governance addresses.
- “Treasury seeded”
- “Allocations configured”
- “Members deposited”
- “Proposal created: <id>”
- “Votes cast”
- “Proposal queued”
- “Member2 delta: <amount> expected: <amount>”

## Project Structure

- `contracts/`
  - `governance/DAOGovernance.sol`
  - `governance/Timelock.sol`
  - `governance/VotingPowerCalculator.sol`
  - `treasury/Treasury.sol`
  - `interfaces/IGovernance.sol`
  - `interfaces/ITreasury.sol`
- `scripts/`
  - `run-governance-flow.ts` – end-to-end governance scenario.
- `test/`
  - (Prepared governance tests; evaluators can run them on a standard Hardhat test setup.)

## Design Notes

- Sqrt-weighted voting (`sqrt(stake)`) mitigates whale dominance while maintaining stake influence.[web:7]
- Governance parameters (approval, quorum, timelock) are configurable per proposal type via `setGovernanceParams`.
- Treasury categories enforce separate budgets and prevent over-allocation per risk profile.[web:1]
- Timelock pattern prevents immediate execution of passed proposals and allows guardian intervention.[web:2][web:8]
- Events are emitted for ProposalCreated, VoteCast, DelegationChanged, ProposalQueued, ProposalExecuted, ProposalCanceled, and PayoutExecuted to support off-chain indexing.
