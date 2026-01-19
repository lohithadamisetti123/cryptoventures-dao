import { describe, it } from "node:test";
import assert from "node:assert/strict";
import hre from "hardhat";
import { expect } from "chai";

describe("CryptoVentures Governance (node:test)", () => {
  it("propose, vote, queue, execute", async () => {
    // Hardhat 3: get per-test network + ethers
    const { ethers } = await hre.network.connect();
    const [deployer, member1, member2] = await ethers.getSigners();

    const Treasury = await ethers.getContractFactory("Treasury");
    const treasury = await Treasury.deploy(deployer.address);
    await treasury.deployed();

    const Timelock = await ethers.getContractFactory("Timelock");
    const timelock = await Timelock.deploy(deployer.address);
    await timelock.deployed();

    const DAOGovernance = await ethers.getContractFactory("DAOGovernance");
    const governance = await DAOGovernance.deploy(
      deployer.address,
      treasury.address,
      timelock.address,
      1
    );
    await governance.deployed();

    const GOVERNANCE_ROLE = ethers.utils.keccak256(
      ethers.utils.toUtf8Bytes("GOVERNANCE_ROLE")
    );
    await treasury.grantRole(GOVERNANCE_ROLE, governance.address);
    await timelock.grantRole(GOVERNANCE_ROLE, governance.address);

    const EXECUTOR_ROLE = ethers.utils.keccak256(
      ethers.utils.toUtf8Bytes("EXECUTOR_ROLE")
    );
    await governance.grantRole(EXECUTOR_ROLE, deployer.address);

    const totalSeed = ethers.utils.parseEther("1000");
    await deployer.sendTransaction({
      to: treasury.address,
      value: totalSeed,
    });

    const highConv = totalSeed.mul(60).div(100);
    const experimental = totalSeed.mul(30).div(100);
    const operational = totalSeed.mul(10).div(100);

    await treasury.configureAllocation(
      0,
      highConv,
      60,
      40,
      7 * 24 * 60 * 60
    );
    await treasury.configureAllocation(
      1,
      experimental,
      50,
      25,
      3 * 24 * 60 * 60
    );
    await treasury.configureAllocation(
      2,
      operational,
      50,
      15,
      1 * 24 * 60 * 60
    );

    await governance
      .connect(member1)
      .deposit({ value: ethers.utils.parseEther("10") });
    await governance
      .connect(member2)
      .deposit({ value: ethers.utils.parseEther("20") });

    const amount = ethers.utils.parseEther("5");
    const tx = await governance
      .connect(member1)
      .propose(0, member2.address, amount, "High conviction investment");
    const receipt = await tx.wait();
    const event = receipt.events.find((e) => e.event === "ProposalCreated");
    const proposalId = event.args.proposalId;

    await ethers.provider.send("hardhat_mine", ["0x5"]);

    await governance.connect(member1).castVote(proposalId, 1);
    await governance.connect(member2).castVote(proposalId, 1);

    await ethers.provider.send("hardhat_mine", ["0x50"]);

    await governance.queue(proposalId);

    await ethers.provider.send("evm_increaseTime", [8 * 24 * 60 * 60]);
    await ethers.provider.send("evm_mine", []);

    const beforeBal = await ethers.provider.getBalance(member2.address);
    await governance.execute(proposalId);
    const afterBal = await ethers.provider.getBalance(member2.address);

    // chai assertion
    expect(afterBal.sub(beforeBal)).to.equal(amount);
    // node:assert assertion
    assert.equal(
      afterBal.sub(beforeBal).toString(),
      amount.toString(),
      "Member2 should receive proposal amount"
    );
  });
});
