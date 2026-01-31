import { ethers } from "hardhat";

async function main() {
    const [deployer, guardian, user1, user2, user3] = await ethers.getSigners();

    console.log("Deploying contracts with the account:", deployer.address);

    // 1. Deploy GovernanceToken
    const GovernanceToken = await ethers.getContractFactory("GovernanceToken");
    const token = await GovernanceToken.deploy(deployer.address);
    await token.waitForDeployment();
    console.log("GovernanceToken deployed to:", await token.getAddress());

    // 2. Deploy Timelock
    const Timelock = await ethers.getContractFactory("Timelock");
    // Pass deploying address as guardian/executor temporarily to set up
    const timelock = await Timelock.deploy(guardian.address, deployer.address);
    await timelock.waitForDeployment();
    console.log("Timelock deployed to:", await timelock.getAddress());

    // 3. Deploy Treasury
    const Treasury = await ethers.getContractFactory("Treasury");
    const treasury = await Treasury.deploy(await token.getAddress(), deployer.address);
    await treasury.waitForDeployment();
    console.log("Treasury deployed to:", await treasury.getAddress());

    // 4. Deploy DAOGovernance
    const DAOGovernance = await ethers.getContractFactory("DAOGovernance");
    const governance = await DAOGovernance.deploy(
        await token.getAddress(),
        await timelock.getAddress(),
        await treasury.getAddress(),
        guardian.address
    );
    await governance.waitForDeployment();
    console.log("DAOGovernance deployed to:", await governance.getAddress());

    // --- Configuration ---

    console.log("Configuring permissions...");

    // Transfer Token ownership to Treasury (so Treasury can mint)
    await token.transferOwnership(await treasury.getAddress());
    console.log("Token ownership transferred to Treasury");

    // Set Timelock in Treasury
    await treasury.setTimelock(await timelock.getAddress());
    console.log("Timelock set in Treasury");

    // Grant Timelock roles to Governance contract
    const PROPOSER_ROLE = await timelock.PROPOSER_ROLE();
    const EXECUTOR_ROLE = await timelock.EXECUTOR_ROLE(); // Required for Governance to execute
    const GUARDIAN_ROLE = await timelock.GUARDIAN_ROLE();
    const GOVERNANCE_ROLE = await timelock.GOVERNANCE_ROLE();

    await timelock.grantRole(GOVERNANCE_ROLE, await governance.getAddress());
    await timelock.grantRole(EXECUTOR_ROLE, await governance.getAddress());
    await timelock.grantRole(GUARDIAN_ROLE, await governance.getAddress()); // If Governance calls cancel
    console.log("Timelock permissions granted to Governance");

    // Grant Executor role on Governance to deployer (so we can execute via Governance)
    const GOV_EXECUTOR_ROLE = await governance.EXECUTOR_ROLE();
    await governance.grantRole(GOV_EXECUTOR_ROLE, deployer.address);

    // --- Seeding Data ---
    console.log("\nSeeding test data...");

    // 1. Members deposit ETH
    const amount1 = ethers.parseEther("100");
    const amount2 = ethers.parseEther("200");
    const amount3 = ethers.parseEther("50");

    await treasury.connect(user1).deposit({ value: amount1 });
    await treasury.connect(user2).deposit({ value: amount2 });
    await treasury.connect(user3).deposit({ value: amount3 });

    // Also deposit for deployer to propose
    await treasury.connect(deployer).deposit({ value: ethers.parseEther("50") });

    console.log("Deposits complete. Voting Power:");
    console.log("User1:", ethers.formatEther(await token.getVotes(user1.address)));
    console.log("User2:", ethers.formatEther(await token.getVotes(user2.address)));

    // Note: ERC20Votes requiring delegation?
    // Our GovernanceToken.sol uses ERC20Votes.
    // Votes are 0 until delegated!
    // We need to delegate.
    await token.connect(user1).delegate(user1.address);
    await token.connect(user2).delegate(user2.address);
    await token.connect(user3).delegate(user3.address);
    await token.connect(deployer).delegate(deployer.address);

    console.log("Delegation complete. Voting Power updated.");
    console.log("User1:", ethers.formatEther(await token.getVotes(user1.address)));

    // 2. Create Proposal (Operational - Low Threshold)
    // Send 1 ETH to User3
    const description = "Operational: Pay service provider";
    // ProposalType.Operational = 2
    await governance.connect(deployer).propose(2, user3.address, ethers.parseEther("1"), description);
    console.log("Proposal 1 created (Operational)");

    // 3. Create Proposal (HighConviction)
    const desc2 = "HighConviction: Invest in Protocol X";
    await governance.connect(deployer).propose(0, user3.address, ethers.parseEther("20"), desc2);
    console.log("Proposal 2 created (HighConviction)");

    // 4. Cast votes
    // Wait for voting delay (1 block)
    // Mine blocks? In localhost, we assume manual mining or auto-mining.
    // If auto-mining, block advances on tx.

    // Helper to mine blocks if needed, but in script we just proceed.

    await governance.connect(user1).castVote(1, 1); // User1 votes FOR proposal 1
    await governance.connect(user2).castVote(1, 1); // User2 votes FOR proposal 1
    console.log("Votes cast on Proposal 1");

    console.log("\nDeployment and Seeding Complete!");

    // Log addresses for frontend/verification
    console.log({
        GovernanceToken: await token.getAddress(),
        Timelock: await timelock.getAddress(),
        Treasury: await treasury.getAddress(),
        DAOGovernance: await governance.getAddress(),
    });
}

main().catch((error) => {
    console.error(error);
    process.exitCode = 1;
});
