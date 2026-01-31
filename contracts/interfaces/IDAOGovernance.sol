// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IDAOGovernance {
    enum ProposalType { HighConviction, Experimental, Operational }
    enum ProposalState { Pending, Active, Defeated, Succeeded, Queued, Executed, Canceled, Expired }

    function propose(
        ProposalType pType,
        address recipient,
        uint256 amount,
        string calldata description
    ) external returns (uint256);

    function castVote(uint256 proposalId, uint8 support) external;
    function queue(uint256 proposalId) external;
    function execute(uint256 proposalId) external;
    function cancel(uint256 proposalId) external;
    function state(uint256 proposalId) external view returns (ProposalState);
    function getEffectiveVotingPower(address account) external view returns (uint256);
}
