// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";

/**
 * @title Timelock
 * @dev Handles queuing and execution of transactions with a time delay.
 */
contract Timelock is AccessControl {
    bytes32 public constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");
    bytes32 public constant GOVERNANCE_ROLE = keccak256("GOVERNANCE_ROLE"); // Role for the Governance contract

    mapping(bytes32 => bool) public queuedTransactions;
    uint256 public constant GRACE_PERIOD = 14 days;

    event TransactionQueued(bytes32 indexed txHash, address indexed target, uint256 value, bytes data, uint256 eta);
    event TransactionExecuted(bytes32 indexed txHash, address indexed target, uint256 value, bytes data);
    event TransactionCanceled(bytes32 indexed txHash);

    constructor(address guardian, address executor) {
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(GUARDIAN_ROLE, guardian);
        _grantRole(EXECUTOR_ROLE, executor);
    }

    receive() external payable {}

    /**
     * @dev Queues a transaction for execution. Only callable by Governance.
     */
    function queueTransaction(
        address target,
        uint256 value,
        bytes calldata data,
        uint256 delay
    ) external onlyRole(GOVERNANCE_ROLE) returns (bytes32) {
        bytes32 txHash = keccak256(abi.encode(target, value, data, block.timestamp + delay));
        require(!queuedTransactions[txHash], "Timelock: already queued");

        queuedTransactions[txHash] = true;
        
        emit TransactionQueued(txHash, target, value, data, block.timestamp + delay);
        return txHash;
    }

    /**
     * @dev Executes a queued transaction. Only callable by Executor.
     */
    function executeTransaction(
        address target,
        uint256 value,
        bytes calldata data,
        uint256 eta
    ) external onlyRole(EXECUTOR_ROLE) payable returns (bytes memory) {
        bytes32 txHash = keccak256(abi.encode(target, value, data, eta));
        require(queuedTransactions[txHash], "Timelock: not queued");
        require(block.timestamp >= eta, "Timelock: not past eta");
        require(block.timestamp <= eta + GRACE_PERIOD, "Timelock: stale");

        queuedTransactions[txHash] = false;

        (bool success, bytes memory returnData) = target.call{value: value}(data);
        require(success, "Timelock: execution failed");

        emit TransactionExecuted(txHash, target, value, data);
        return returnData;
    }

    /**
     * @dev Cancels a transaction. Callable by Guardian.
     */
    function cancelTransaction(
        address target,
        uint256 value,
        bytes calldata data,
        uint256 eta
    ) external onlyRole(GUARDIAN_ROLE) {
        bytes32 txHash = keccak256(abi.encode(target, value, data, eta));
        require(queuedTransactions[txHash], "Timelock: not queued");

        queuedTransactions[txHash] = false;
        emit TransactionCanceled(txHash);
    }
}
