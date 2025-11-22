## Overview

This PR introduces the governance-governor smart contract, enabling decentralized governance with stake-weighted voting, quorum enforcement, and automated proposal execution.

## What's Changed

### New Contract: governance-governor

A comprehensive Clarity smart contract (353 lines) implementing democratic governance:

**Core Functionality**
- Stake-based voting power registration
- Proposal creation and lifecycle management
- Weighted voting with duplicate prevention
- Quorum and approval threshold enforcement
- Automated proposal finalization
- Execution tracking

**Key Features**
- **Voting Power**: Stake STX to gain proportional voting influence
- **Proposal States**: Six-state lifecycle (pending, active, succeeded, failed, executed, cancelled)
- **Democratic Thresholds**: 20% quorum, 51% approval required
- **Time-Locked Voting**: 5-day voting periods with 10-block delay
- **Voter Tracking**: List up to 100 voters per proposal

**Public Functions**
- `register-voter`: Stake STX for voting power
- `withdraw-voting-power`: Reclaim staked tokens
- `create-proposal`: Initialize governance proposal with title and description
- `activate-proposal`: Transition from pending to active state
- `cast-vote`: Submit weighted vote (yes/no)
- `finalize-proposal`: Calculate results and update state
- `execute-proposal`: Mark successful proposal as executed
- `cancel-proposal`: Proposer/owner cancels pending proposal

**Read-Only Functions**
- `get-proposal`: Fetch proposal details
- `get-vote`: Check individual vote
- `get-voter-power`: View staking balance
- `get-proposal-voters`: List all voters
- `get-governance-stats`: Network statistics
- `get-proposal-results`: Calculate percentages
- `can-vote`: Check voting eligibility

## Technical Details

**Security Features**
- Stake requirements prevent spam
- Duplicate voting prevented
- Time-lock enforcement
- State machine prevents invalid transitions
- Access control for cancellation

**Constants**
- Minimum stake: 1 STX
- Voting period: 720 blocks (~5 days)
- Quorum threshold: 20%
- Approval threshold: 51%

## Testing

Contract passes `clarinet check`.

## Impact

Enables democratic crowdfunding governance with transparent, verifiable decision-making.
