# CryptoVentures DAO Governance System

A production-grade decentralized governance system for CryptoVentures DAO, featuring weighted voting, delegation, time-locked execution, and multi-tier treasury management.

## Architecture

The system consists of three main smart contracts:

1.  **DAOGovernance.sol**: The core governance logic.
    - Manages proposal lifecycle (Pending -> Active -> Succeeded -> Queued -> Executed).
    - Implements weighted voting using **Square Root Weighting** to reduce whale dominance (`Math.sqrt(votes)`).
    - Handles quorum and approval thresholds based on proposal types.
    - Supports delegation via the underlying GovernanceToken.

2.  **Treasury.sol**: Manages DAO funds.
    - Tracks allocations for *High-Conviction* (60%), *Experimental* (30%), and *Operational* (10%) proposals.
    - Enforces spending limits based on total managed assets.
    - Allows members to deposit ETH (minting GovernanceTokens) and withdraw proportionally.

3.  **Timelock.sol**: Enforces security delays.
    - Queues approved proposals for a configurable delay (1-7 days).
    - Executes transactions targeting the Treasury.
    - Allows a Guardian to cancel malicious proposals during the timelock.

4.  **GovernanceToken.sol**: ERC20 voting token.
    - EXTENDS OpenZeppelin `ERC20Votes`.
    - Handles vote checkpointing and delegation.

5.  **VotingPowerCalculator.sol**: Library for Quadratic Voting logic.
    - Encapsulates the `Math.sqrt` logic used to dampen whale influence.

## Directory Structure
- `contracts/governance/`: Core governance contracts (`DAOGovernance`, `Timelock`, `Token`, `Calculator`).
- `contracts/treasury/`: Treasury and fund management.
- `contracts/access/`: Access control documentation.
- `contracts/interfaces/`: Interface definitions (`IDAOGovernance`, `ITreasury`).
- `scripts/`: Deployment and Seeding scripts.
- `test/`: Comprehensive test suite.

## Setup & Deployment

### Prerequisites
- Node.js & npm
- Hardhat

### Installation
```bash
npm install
```

### Configuration
Create a `.env` file based on `.env.example`.
```bash
cp .env.example .env
```

### Compile
```bash
npx hardhat compile
```

### Test
Run the comprehensive test suite:
```bash
npx hardhat test
```

### Deployment
Deploy to local Hardhat network and seed with test data:
```bash
npx hardhat run scripts/deploy.ts --network localhost
```

## Governance Parameters

| Parameter | High-Conviction | Experimental | Operational |
|-----------|----------------|--------------|-------------|
| **Approval** | 60% | 50% | 50% |
| **Quorum** | 40% | 25% | 15% |
| **Timelock** | 7 Days | 3 Days | 1 Day |

## Design Decisions

- **Voting Mechanism**: Quadratic Voting (Sqrt of Stake) was chosen to mitigate whale dominance while still respecting skin-in-the-game.
- **Treasury Limits**: Spending limits are calculated dynamically based on total managed funds (Current Balance + Total Spent) to ensure consistent allocation ratios over time.
- **Timelock Pattern**: A dedicated Timelock contract is used to decouple execution permission from the governance logic, allowing future upgrades or multiple proposers.
- **Gas Optimization**: Usage of `viaIR` is enabled to handle complex struct operations in `DAOGovernance`.

## Usage

1. **Delegate**: Members must delegate (even to themselves) to activate voting power.
2. **Propose**: Call `propose(...)` with type, recipient, amount, and description.
3. **Vote**: Call `castVote(...)` during the Active period.
4. **Queue**: Call `queue(...)` after the proposal passes.
5. **Execute**: Call `execute(...)` after the timelock delay.

