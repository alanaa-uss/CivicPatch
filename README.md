# CivicPatch

**Version:** 1.0.0

CivicPatch is a Stacks smart contract that facilitates community-improvement project selection and local initiative prioritization on-chain. It enables communities to propose, vote on, and prioritize local improvement initiatives. Residents can submit project proposals, stake STX tokens to signal priority, and the community collectively decides which projects move forward.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Contract Constants and Parameters](#contract-constants-and-parameters)
- [Contract Functions](#contract-functions)
  - [Public Functions](#public-functions)
  - [Read-Only Functions](#read-only-functions)
  - [Private Functions](#private-functions)
- [Data Storage](#data-storage)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Error Reference](#error-reference)
- [License](#license)

---

## Features

- **Proposal Submission** -- Any community member can submit a project proposal with a title, description, category, and configurable voting duration.
- **Stake-Weighted Voting** -- Voters must stake a minimum of 1 STX when casting a vote, providing skin-in-the-game signaling.
- **On-Chain Finalization** -- After the voting window closes, anyone can trigger proposal finalization. Proposals that meet the 60% approval threshold are marked as approved; otherwise they are rejected.
- **Stake Reclamation** -- Once a proposal is finalized, voters can reclaim their staked STX regardless of whether the proposal was approved or rejected.
- **Double-Vote Prevention** -- Each principal can only vote once per proposal.
- **Transparent Tallying** -- All vote counts, stake totals, and proposal statuses are readable on-chain.

---

## Architecture Overview

CivicPatch follows a straightforward proposal lifecycle:

```
Submit Proposal --> Voting Window Opens --> Voters Cast Votes (with STX stake)
      |                                            |
      |                                            v
      |                                   Voting Window Closes
      |                                            |
      |                                            v
      |                                   Finalize Proposal
      |                                     /            \
      |                                    v              v
      |                              APPROVED          REJECTED
      |                                    \              /
      |                                     v            v
      +------------------------------> Reclaim Stakes
```

---

## Contract Constants and Parameters

| Constant | Value | Description |
|---|---|---|
| `MIN_VOTE_DURATION` | `u144` (~1 day) | Minimum voting period in Stacks blocks |
| `MAX_VOTE_DURATION` | `u4320` (~30 days) | Maximum voting period in Stacks blocks |
| `MIN_STAKE_AMOUNT` | `u1000000` (1 STX) | Minimum stake required to vote, in microSTX |
| `APPROVAL_THRESHOLD` | `u60` (60%) | Percentage of for-votes required for approval |
| `STATUS_ACTIVE` | `u1` | Proposal is open for voting |
| `STATUS_APPROVED` | `u2` | Proposal passed after finalization |
| `STATUS_REJECTED` | `u3` | Proposal failed after finalization |

---

## Contract Functions

### Public Functions

#### `submit-proposal`

Submit a new community improvement proposal.

| Parameter | Type | Description |
|---|---|---|
| `title` | `(string-ascii 80)` | Short title for the proposal |
| `description` | `(string-ascii 280)` | Detailed description of the proposed initiative |
| `category` | `(string-ascii 40)` | Category label (e.g., "infrastructure", "parks", "safety") |
| `duration` | `uint` | Voting window length in blocks (must be between 144 and 4320) |

**Returns:** `(ok uint)` -- the new proposal ID.

**Behavior:**
- Validates that title, description, and category are non-empty.
- Validates that duration falls within the allowed range.
- Creates the proposal with status `STATUS_ACTIVE` and records the current block height as the start.
- Increments the global proposal counter.

---

#### `vote`

Cast a vote on an active proposal with an STX stake.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to vote on |
| `support` | `bool` | `true` to vote in favor, `false` to vote against |
| `stake-amount` | `uint` | Amount of microSTX to stake (minimum 1,000,000 / 1 STX) |

**Returns:** `(ok true)` on success.

**Behavior:**
- Asserts the proposal exists and is currently active (within its voting window).
- Prevents double voting by the same principal.
- Validates that the stake amount meets the minimum threshold.
- Transfers the staked STX from the voter to the contract.
- Records the vote direction and stake amount.
- Updates the proposal vote tallies and total staked amount.

---

#### `finalize-proposal`

Finalize a proposal after its voting period has ended.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the proposal to finalize |

**Returns:** `(ok uint)` -- the new status (`u2` for approved, `u3` for rejected).

**Behavior:**
- Asserts the proposal has not already been finalized.
- Asserts the voting period has ended (current block height exceeds the proposal end block).
- Calculates the approval percentage: `(votes-for * 100) / total-votes`.
- Sets the proposal status to `STATUS_APPROVED` if the approval percentage is >= 60%, otherwise `STATUS_REJECTED`.
- Increments the total finalized counter.

---

#### `reclaim-stake`

Reclaim staked STX after a proposal has been finalized.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | ID of the finalized proposal |

**Returns:** `(ok uint)` -- the amount of microSTX returned.

**Behavior:**
- Asserts the proposal has been finalized (status is approved or rejected).
- Asserts the caller has an existing stake on the proposal.
- Transfers the staked STX from the contract back to the caller.
- Zeros out the stake in the voter record to prevent double reclamation.
- Updates the caller's total active stake tracking.

---

### Read-Only Functions

#### `get-proposal`

Returns the full proposal record for a given proposal ID, or `none` if not found.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The proposal ID to look up |

**Returns:** `(optional { title, description, category, proposer, start-block, end-block, votes-for, votes-against, total-staked, status })`

---

#### `get-proposal-count`

Returns the total number of proposals that have been created.

**Parameters:** None

**Returns:** `uint`

---

#### `get-finalized-count`

Returns the total number of proposals that have been finalized.

**Parameters:** None

**Returns:** `uint`

---

#### `get-vote-record`

Returns the vote record for a specific voter on a specific proposal, or `none` if the voter has not voted.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The proposal ID |
| `voter` | `principal` | The voter's principal address |

**Returns:** `(optional { vote: bool, staked: uint })`

---

#### `get-user-total-stakes`

Returns the total microSTX a user currently has staked across all active proposals.

| Parameter | Type | Description |
|---|---|---|
| `user` | `principal` | The user's principal address |

**Returns:** `uint` (defaults to `u0` if no stakes found)

---

#### `is-active`

Checks whether a proposal is currently accepting votes.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The proposal ID |

**Returns:** `(ok bool)`

---

#### `get-vote-summary`

Returns a summary of the current voting results for a proposal.

| Parameter | Type | Description |
|---|---|---|
| `proposal-id` | `uint` | The proposal ID |

**Returns:** `(ok { votes-for, votes-against, total-staked, status, blocks-remaining })` or `ERR_PROPOSAL_NOT_FOUND`

---

### Private Functions

#### `is-proposal-active`

Internal helper that checks whether a proposal exists, has `STATUS_ACTIVE`, and the current block height falls within its voting window.

#### `is-voting-ended`

Internal helper that checks whether the current block height has surpassed the proposal's end block.

---

## Data Storage

| Map / Variable | Key | Value | Purpose |
|---|---|---|---|
| `proposals` | `uint` (proposal ID) | Proposal record (title, description, category, proposer, blocks, votes, stake, status) | Core proposal storage |
| `voter-record` | `{ proposal-id: uint, voter: principal }` | `{ vote: bool, staked: uint }` | Tracks individual votes and stakes per proposal |
| `user-stakes` | `principal` | `uint` | Tracks each user's total active stake across all proposals |
| `proposal-counter` | -- | `uint` | Auto-incrementing proposal ID counter |
| `total-finalized` | -- | `uint` | Count of finalized proposals |

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Stacks CLI](https://docs.stacks.co/references/stacks-cli) (for deployment)

### Setup

1. Install Clarinet if you have not already:

```bash
brew install clarinet
```

Or via cargo:

```bash
cargo install clarinet-cli
```

2. Create a new Clarinet project:

```bash
clarinet new civicpatch
cd civicpatch
```

3. Add the contract to the project. Place the contract source in the `contracts/` directory:

```bash
cp CivicPatch.clar contracts/CivicPatch.clar
```

4. Register the contract in `Clarinet.toml` if not auto-detected. Ensure the following entry exists under `[contracts]`:

```toml
[contracts.CivicPatch]
path = "contracts/CivicPatch.clar"
```

5. Verify the contract compiles:

```bash
clarinet check
```

---

## Testing

1. Launch the Clarinet console for interactive testing:

```bash
clarinet console
```

2. In the console, you can call contract functions directly:

```clarity
;; Submit a proposal with a 144-block voting period
(contract-call? .CivicPatch submit-proposal "Fix Main Street Potholes" "Repair and resurface the 200 block of Main Street" "infrastructure" u144)

;; Vote in favor with a 5 STX stake
(contract-call? .CivicPatch vote u1 true u5000000)

;; Check vote summary
(contract-call? .CivicPatch get-vote-summary u1)

;; After voting window closes, finalize
(contract-call? .CivicPatch finalize-proposal u1)

;; Reclaim your stake
(contract-call? .CivicPatch reclaim-stake u1)
```

3. To advance the chain tip in Clarinet console (simulating block progression), use:

```
::advance_chain_tip 150
```

4. Write unit tests in the `tests/` directory using Clarinet's Vitest integration:

```bash
clarinet test
```

---

## Deployment

### Testnet Deployment

1. Configure your deployment plan for testnet:

```bash
clarinet deployments generate --testnet
```

2. Review and edit the generated deployment plan in `deployments/default.testnet-plan.yaml`.

3. Apply the deployment:

```bash
clarinet deployments apply --testnet
```

4. Monitor the deployment transaction on the [Stacks Explorer (testnet)](https://explorer.stacks.co/?chain=testnet).

### Mainnet Deployment

1. Generate a mainnet deployment plan:

```bash
clarinet deployments generate --mainnet
```

2. Review the deployment plan carefully. Ensure the deployer wallet is correctly configured and funded with enough STX to cover transaction fees.

3. Apply the deployment:

```bash
clarinet deployments apply --mainnet
```

4. Verify the deployed contract on the [Stacks Explorer](https://explorer.stacks.co/).

---

## Usage Examples

### Submitting a Proposal

A community member wants to propose a new park bench installation:

```clarity
(contract-call? .CivicPatch submit-proposal
    "Install Park Benches on Elm Ave"
    "Add 6 weather-resistant benches along the Elm Avenue walking path between 3rd and 7th Street"
    "parks"
    u1008  ;; ~7 days
)
;; Returns: (ok u1)
```

### Voting on a Proposal

A resident votes in favor and stakes 2 STX:

```clarity
(contract-call? .CivicPatch vote u1 true u2000000)
;; Returns: (ok true)
```

Another resident votes against and stakes 1 STX:

```clarity
(contract-call? .CivicPatch vote u1 false u1000000)
;; Returns: (ok true)
```

### Checking Results

```clarity
(contract-call? .CivicPatch get-vote-summary u1)
;; Returns: (ok { votes-for: u1, votes-against: u1, total-staked: u3000000, status: u1, blocks-remaining: u900 })
```

### Finalizing and Reclaiming

After the voting window closes:

```clarity
(contract-call? .CivicPatch finalize-proposal u1)
;; Returns: (ok u2) if approved, (ok u3) if rejected

(contract-call? .CivicPatch reclaim-stake u1)
;; Returns: (ok u2000000) -- staked amount returned
```

---

## Error Reference

| Code | Constant | Description |
|---|---|---|
| `u100` | `ERR_NOT_AUTHORIZED` | Caller is not authorized for this action |
| `u101` | `ERR_PROPOSAL_NOT_FOUND` | No proposal exists with the given ID |
| `u102` | `ERR_ALREADY_VOTED` | Caller has already voted on this proposal |
| `u103` | `ERR_PROPOSAL_EXPIRED` | Proposal voting window has closed |
| `u104` | `ERR_PROPOSAL_STILL_ACTIVE` | Proposal voting window has not yet ended |
| `u105` | `ERR_INVALID_TITLE` | Title is empty |
| `u106` | `ERR_INVALID_DESCRIPTION` | Description is empty |
| `u107` | `ERR_INVALID_DURATION` | Duration is outside the allowed range (144--4320 blocks) |
| `u108` | `ERR_PROPOSAL_FINALIZED` | Proposal has already been finalized |
| `u109` | `ERR_INSUFFICIENT_STAKE` | Stake amount is below the 1 STX minimum |
| `u110` | `ERR_NO_STAKE_TO_RECLAIM` | Caller has no stake to reclaim on this proposal |
| `u111` | `ERR_INVALID_CATEGORY` | Category is empty |

---

## License

This project is open source. See the LICENSE file for details.