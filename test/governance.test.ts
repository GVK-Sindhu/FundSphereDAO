import { expect } from "chai";
import { ethers } from "hardhat";
import { time, mine } from "@nomicfoundation/hardhat-toolbox/network-helpers";

describe("DAOGovernance System", function () {
    let token: any, timelock: any, treasury: any, governance: any;
    let deployer: any, guardian: any, user1: any, user2: any, user3: any;

    beforeEach(async function () {
        [deployer, guardian, user1, user2, user3] = await ethers.getSigners();

        // Deploy Token
        const GovernanceToken = await ethers.getContractFactory("GovernanceToken");
        token = await GovernanceToken.deploy(deployer.address);

        // Deploy Timelock
        const Timelock = await ethers.getContractFactory("Timelock");
        timelock = await Timelock.deploy(guardian.address, deployer.address);

        // Deploy Treasury
        const Treasury = await ethers.getContractFactory("Treasury");
        treasury = await Treasury.deploy(await token.getAddress(), deployer.address);

        // Deploy Governance
        const DAOGovernance = await ethers.getContractFactory("DAOGovernance");
        governance = await DAOGovernance.deploy(
            await token.getAddress(),
            await timelock.getAddress(),
            await treasury.getAddress(),
            guardian.address
        );

        // Setup Permissions
        await token.transferOwnership(await treasury.getAddress());
        await treasury.setTimelock(await timelock.getAddress());

        const GOVERNANCE_ROLE = await timelock.GOVERNANCE_ROLE();
        const EXECUTOR_ROLE = await timelock.EXECUTOR_ROLE();

        await timelock.grantRole(GOVERNANCE_ROLE, await governance.getAddress());
        await timelock.grantRole(EXECUTOR_ROLE, await governance.getAddress());

        // Grant Executor to deployer on Governance for testing execution
        const GOV_EXECUTOR_ROLE = await governance.EXECUTOR_ROLE();
        await governance.grantRole(GOV_EXECUTOR_ROLE, deployer.address);

        // Seed Data
        await treasury.connect(user1).deposit({ value: ethers.parseEther("100") });
        await token.connect(user1).delegate(user1.address);

        await treasury.connect(user2).deposit({ value: ethers.parseEther("200") });
        await token.connect(user2).delegate(user2.address);

        await treasury.connect(user3).deposit({ value: ethers.parseEther("50") });
        await token.connect(user3).delegate(user3.address);

        await treasury.connect(deployer).deposit({ value: ethers.parseEther("20") });
        await token.connect(deployer).delegate(deployer.address);
    });

    it("Should return correct effective voting power (Quadratic)", async function () {
        // User1 deposited 100 ETH. Sqrt(100) = 10 (scaled).
        // 100 * 10^18 -> Sqrt -> 10 * 10^9
        const power = await governance.getEffectiveVotingPower(user1.address);
        // Sqrt(100e18) = 10e9.
        expect(power).to.equal(10000000000n);
    });

    it("Should allow a member to create a proposal", async function () {
        const description = "Test Proposal";
        const amount = ethers.parseEther("1");
        // Type 2 = Operational
        await expect(governance.connect(deployer).propose(2, user3.address, amount, description))
            .to.emit(governance, "ProposalCreated")
            .withArgs(1, deployer.address, 2, amount, user3.address);

        const state = await governance.state(1);
        expect(state).to.equal(0); // Pending
    });

    it("Should prevent proposal if stake is too low", async function () {
        await expect(governance.connect(guardian).propose(2, user3.address, 0, "Fail"))
            .to.be.revertedWith("Insufficient stake");
    });

    it("Should transition state from Pending to Active", async function () {
        await governance.connect(deployer).propose(2, user3.address, ethers.parseEther("1"), "Test");

        // Mine block to pass voting delay (startBlock + 1)
        await mine(2);

        const state = await governance.state(1);
        expect(state).to.equal(1); // Active
    });

    it("Should calculate votes correctly (Quadratic)", async function () {
        await governance.connect(deployer).propose(2, user3.address, ethers.parseEther("1"), "Test");

        // Mine delay
        await mine(2);

        await governance.connect(user1).castVote(1, 1); // For

        const proposal = await governance.proposals(1);
        expect(proposal.forVotes).to.be.gt(0);
    });

    it("Should require Quorum to pass", async function () {
        await governance.connect(deployer).propose(0, user3.address, ethers.parseEther("1"), "HighConviction");
        // Mine delay
        await mine(2);

        await governance.connect(user1).castVote(1, 1); // For (100 eth)

        // End voting period (50400 blocks)
        await mine(50401);

        const state = await governance.state(1);
        expect(state).to.equal(2); // Defeated
    });

    it("Should pass if Quorum and Approval met, then Queue and Execute", async function () {
        await governance.connect(deployer).propose(2, user3.address, ethers.parseEther("1"), "Operational");
        await mine(2);

        await governance.connect(user1).castVote(1, 1); // For

        // End voting
        await mine(50401);

        const state = await governance.state(1);
        expect(state).to.equal(3); // Succeeded

        // Queue
        await expect(governance.queue(1)).to.emit(governance, "ProposalQueued");

        const stateQueued = await governance.state(1);
        expect(stateQueued).to.equal(4); // Queued

        await expect(governance.execute(1)).to.be.reverted;

        // Wait Timelock (increase TIME, not blocks needed for timelock check actually? 
        // Timelock uses block.timestamp.
        // So we use time.increase)
        await time.increase(86400 + 100);

        // Execute
        await expect(governance.execute(1)).to.emit(governance, "ProposalExecuted");

        const stateExec = await governance.state(1);
        expect(stateExec).to.equal(5); // Executed

        await expect(governance.execute(1)).to.be.revertedWith("Proposal not queued");
    });

    it("Should enforce Treasury limits", async function () {
        const excessive = ethers.parseEther("50");
        await governance.connect(deployer).propose(2, user3.address, excessive, "Too much");
        await mine(2);

        await governance.connect(user2).castVote(2, 1); // 200 ETH

        await mine(50401);
        await governance.queue(2);
        await time.increase(86400 + 100);

        await expect(governance.execute(2)).to.be.reverted;
    });
});
