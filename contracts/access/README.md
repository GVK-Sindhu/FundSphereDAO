# Access Control

We utilize OpenZeppelin's `AccessControl.sol` directly in our contracts (`DAOGovernance.sol`, `Timelock.sol`) to minimize attack surface and leverage battle-tested permission management.

## Roles
- `PROPOSER_ROLE`: Can create proposals.
- `EXECUTOR_ROLE`: Can execute queued proposals (assigned to DAOGovernance and other designated executors).
- `GUARDIAN_ROLE`: Emergency role to cancel malicious proposals.
- `GOVERNANCE_ROLE`: Specialized role in Timelock to allow queuing.
