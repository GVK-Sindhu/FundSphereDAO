// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "../treasury/Treasury.sol";
import "./Timelock.sol";
import "./GovernanceToken.sol";
import "./VotingPowerCalculator.sol";

contract DAOGovernance is AccessControl {
    bytes32 public constant PROPOSER_ROLE = keccak256("PROPOSER_ROLE");
    bytes32 public constant EXECUTOR_ROLE = keccak256("EXECUTOR_ROLE");
    bytes32 public constant GUARDIAN_ROLE = keccak256("GUARDIAN_ROLE");

    GovernanceToken public token;
    Timelock public timelockContract;
    Treasury public treasuryContract;

    uint256 public constant MIN_PROPOSAL_STAKE = 10 * 10**18;
    uint256 public constant VOTING_DELAY = 1; 
    uint256 public constant VOTING_PERIOD = 50400; // ~1 week

    enum ProposalType { HighConviction, Experimental, Operational }
    enum ProposalState { Pending, Active, Defeated, Succeeded, Queued, Executed, Canceled, Expired }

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
        
        uint256 rawForVotes;
        uint256 rawAgainstVotes;
        uint256 rawAbstainVotes;

        bool canceled;
        bool executed;
        uint256 eta;
        mapping(address => bool) hasVoted;
    }

    mapping(uint256 => Proposal) public proposals;
    uint256 public proposalCount;

    event ProposalCreated(uint256 indexed proposalId, address indexed proposer, ProposalType proposalType, uint256 amount, address recipient);
    event VoteCast(uint256 indexed proposalId, address indexed voter, uint8 support, uint256 weight);
    event ProposalQueued(uint256 indexed proposalId, uint256 eta);
    event ProposalExecuted(uint256 indexed proposalId);
    event ProposalCanceled(uint256 indexed proposalId);

    constructor(address _token, address _timelock, address _treasury, address _guardian) {
        token = GovernanceToken(_token);
        timelockContract = Timelock(payable(_timelock));
        treasuryContract = Treasury(payable(_treasury));

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(GUARDIAN_ROLE, _guardian);
        _grantRole(EXECUTOR_ROLE, msg.sender);
    }

    function propose(
        ProposalType pType,
        address recipient,
        uint256 amount,
        string calldata description
    ) external returns (uint256) {
        require(token.getVotes(msg.sender) >= MIN_PROPOSAL_STAKE, "Insufficient stake");
        require(address(treasuryContract).balance >= amount, "Insufficient treasury ETH");

        proposalCount++;
        uint256 pid = proposalCount;
        Proposal storage p = proposals[pid];
        p.id = pid;
        p.proposer = msg.sender;
        p.proposalType = pType;
        p.recipient = recipient;
        p.amount = amount;
        p.description = description;
        p.startBlock = block.number + VOTING_DELAY;
        p.endBlock = block.number + VOTING_DELAY + VOTING_PERIOD;
        
        emit ProposalCreated(pid, msg.sender, pType, amount, recipient);
        return pid;
    }

    function castVote(uint256 proposalId, uint8 support) external {
        require(state(proposalId) == ProposalState.Active, "Voting is closed");
        Proposal storage p = proposals[proposalId];
        require(!p.hasVoted[msg.sender], "Already voted");

        uint256 rawVotes = token.getPastVotes(msg.sender, p.startBlock);
        require(rawVotes > 0, "No voting power");

        // Use Library
        uint256 weight = VotingPowerCalculator.calculateVotingPower(rawVotes);

        p.hasVoted[msg.sender] = true;

        if (support == 0) {
            p.againstVotes += weight;
            p.rawAgainstVotes += rawVotes;
        } else if (support == 1) {
            p.forVotes += weight;
            p.rawForVotes += rawVotes;
        } else {
            p.abstainVotes += weight;
            p.rawAbstainVotes += rawVotes;
        }

        emit VoteCast(proposalId, msg.sender, support, weight);
    }

    function queue(uint256 proposalId) external {
        require(state(proposalId) == ProposalState.Succeeded, "Proposal not succeeded");
        
        Proposal storage p = proposals[proposalId];
        
        uint256 delay = _getTimelockDelay(p.proposalType);
        uint256 eta = block.timestamp + delay;
        p.eta = eta;

        bytes memory data = abi.encodeWithSelector(
            Treasury.releaseFunds.selector,
            p.recipient,
            p.amount,
            uint8(p.proposalType)
        );

        timelockContract.queueTransaction(address(treasuryContract), 0, data, delay);
        
        emit ProposalQueued(proposalId, eta);
    }

    function execute(uint256 proposalId) external onlyRole(EXECUTOR_ROLE) {
        require(state(proposalId) == ProposalState.Queued, "Proposal not queued");
        Proposal storage p = proposals[proposalId];
        
        p.executed = true;

        bytes memory data = abi.encodeWithSelector(
            Treasury.releaseFunds.selector,
            p.recipient,
            p.amount,
            uint8(p.proposalType)
        );

        timelockContract.executeTransaction(address(treasuryContract), 0, data, p.eta);
        
        emit ProposalExecuted(proposalId);
    }

    function cancel(uint256 proposalId) external onlyRole(GUARDIAN_ROLE) {
        Proposal storage p = proposals[proposalId];
        require(!p.executed && !p.canceled, "Cannot cancel");

        p.canceled = true;

        if (p.eta != 0) {
             bytes memory data = abi.encodeWithSelector(
                Treasury.releaseFunds.selector,
                p.recipient,
                p.amount,
                uint8(p.proposalType)
            );
            timelockContract.cancelTransaction(address(treasuryContract), 0, data, p.eta);
        }

        emit ProposalCanceled(proposalId);
    }

    function getEffectiveVotingPower(address account) external view returns (uint256) {
        return VotingPowerCalculator.calculateVotingPower(token.getVotes(account));
    }

    function state(uint256 proposalId) public view returns (ProposalState) {
        Proposal storage p = proposals[proposalId];
        
        if (p.canceled) return ProposalState.Canceled;
        if (p.executed) return ProposalState.Executed;
        
        if (block.number <= p.startBlock) return ProposalState.Pending;
        if (block.number <= p.endBlock) return ProposalState.Active;

        bool succeed = _voteSucceeded(proposalId) && _quorumReached(proposalId);

        if (p.eta == 0) {
            if (succeed) return ProposalState.Succeeded;
            return ProposalState.Defeated;
        }

        if (block.timestamp >= p.eta + timelockContract.GRACE_PERIOD()) {
             return ProposalState.Expired;
        }
        return ProposalState.Queued;
    }

    function _quorumReached(uint256 proposalId) internal view returns (bool) {
        Proposal storage p = proposals[proposalId];
        
        uint256 totalRawVotes = p.rawForVotes + p.rawAgainstVotes + p.rawAbstainVotes;
        uint256 totalSupply = token.getPastTotalSupply(p.startBlock);
        if (totalSupply == 0) return false;

        uint256 quorumThreshold; 
        
        if (p.proposalType == ProposalType.HighConviction) quorumThreshold = 40;
        else if (p.proposalType == ProposalType.Experimental) quorumThreshold = 25;
        else quorumThreshold = 15;

        return (totalRawVotes * 100) / totalSupply >= quorumThreshold;
    }

    function _voteSucceeded(uint256 proposalId) internal view returns (bool) {
         Proposal storage p = proposals[proposalId];
         uint256 totalOpinions = p.forVotes + p.againstVotes; 
         if (totalOpinions == 0) return false;
         
         uint256 threshold;
         if (p.proposalType == ProposalType.HighConviction) threshold = 60;
         else threshold = 50;

         return (p.forVotes * 100) / totalOpinions >= threshold;
    }
    
    function _getTimelockDelay(ProposalType pType) internal pure returns (uint256) {
        if (pType == ProposalType.HighConviction) return 7 days;
        if (pType == ProposalType.Experimental) return 3 days;
        return 1 days;
    }
}
