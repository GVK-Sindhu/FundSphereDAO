// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "../governance/GovernanceToken.sol";

contract Treasury is Ownable {
    GovernanceToken public governanceToken;
    address public timelock;

    enum ProposalType { HighConviction, Experimental, Operational }

    struct TreasuryAllocation {
        uint256 totalSpent;
        uint256 limitPercentage; // 0-100
    }

    mapping(ProposalType => TreasuryAllocation) public allocations;
    uint256 public totalSpent; // Total spent across all categories

    event Deposit(address indexed user, uint256 amount);
    event Withdrawal(address indexed user, uint256 tokenAmount, uint256 ethAmount);
    event FundsReleased(address indexed recipient, uint256 amount, ProposalType category);

    modifier onlyTimelock() {
        require(msg.sender == timelock, "Treasury: caller is not timelock");
        _;
    }

    constructor(address _governanceToken, address _initialOwner) Ownable(_initialOwner) {
        governanceToken = GovernanceToken(_governanceToken);
        
        // Initialize allocations
        allocations[ProposalType.HighConviction].limitPercentage = 60;
        allocations[ProposalType.Experimental].limitPercentage = 30;
        allocations[ProposalType.Operational].limitPercentage = 10;
    }

    function setTimelock(address _timelock) external onlyOwner {
        timelock = _timelock;
    }

    /**
     * @dev Members deposit ETH and receive GovernanceTokens 1:1.
     */
    function deposit() external payable {
        require(msg.value > 0, "Amount must be > 0");
        governanceToken.mint(msg.sender, msg.value);
        emit Deposit(msg.sender, msg.value);
    }

    /**
     * @dev Proportional withdrawal: (tokenAmount / totalSupply) * treasuryBalance.
     */
    function withdraw(uint256 tokenAmount) external {
        require(tokenAmount > 0, "Amount must be > 0");
        uint256 totalSupply = governanceToken.totalSupply();
        require(totalSupply > 0, "No tokens");

        // Calculate share of the current balance
        // If the DAO has spent funds, members get back less than they put in (fair share).
        uint256 ethAmount = (address(this).balance * tokenAmount) / totalSupply;

        governanceToken.burn(msg.sender, tokenAmount);
        (bool success, ) = payable(msg.sender).call{value: ethAmount}("");
        require(success, "Transfer failed");

        emit Withdrawal(msg.sender, tokenAmount, ethAmount);
    }

    /**
     * @dev Releases funds for an executed proposal. Only callable by Timelock.
     */
    function releaseFunds(address recipient, uint256 amount, uint8 categoryInt) external onlyTimelock {
        require(address(this).balance >= amount, "Insufficient treasury balance");
        
        ProposalType category = ProposalType(categoryInt);

        // Check allocation limits
        TreasuryAllocation storage alloc = allocations[category];
        uint256 totalManaged = address(this).balance + totalSpent; // Approximate 'Assets Under Management' if we consider spent stats
        // Wait, if we use balance + totalSpent, it represents lifetime managed funds (assuming no withdrawals).
        // With withdrawals, this is tricky.
        // Let's settle on: Limit based on CURRENT balance available? No, that prevents spending.
        // Let's use a simpler heuristic: Max Spend per category is percentage of (Current Balance + Amount to Spend).
        // Or strictly: We want to preserve a portfolio ratio.
        // "One-Size-Fits-All Approvals: The DAO wants to allocate its treasury strategically: 60% for high-conviction..."
        // This implies target portfolio weights.
        // Strategy: Check if "Spent in Category" / "Total Spent" exceeds limit? No.
        // Let's use: (Spent[Category] + amount) / (TotalSpent + amount + CurrentBalance) <= LimitPercentage.
        // Denominator is "Total Value" = Cash + Spent.
        // This ensures that we don't spend more than X% of the TOTAL resources on a category.

        uint256 totalValue = address(this).balance + totalSpent; // Total historical value (minus withdrawals)
        // Adjust for this spending logic: The amount is leaving balance and entering spent.
        // Post-execution:
        // Balance = OldBalance - amount
        // Spent = OldSpent + amount
        // TotalValue remains constant (ignoring external income/withdrawals for a moment).
        // So we check: (alloc.totalSpent + amount) <= (totalValue * alloc.limitPercentage / 100)
        
        uint256 maxAllowed = (totalValue * alloc.limitPercentage) / 100;
        require(alloc.totalSpent + amount <= maxAllowed, "Exceeds allocation limit");

        alloc.totalSpent += amount;
        totalSpent += amount;

        (bool success, ) = payable(recipient).call{value: amount}("");
        require(success, "Transfer failed");

        emit FundsReleased(recipient, amount, category);
    }

    receive() external payable {}
}
