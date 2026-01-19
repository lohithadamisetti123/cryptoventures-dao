import { ethers } from "hardhat";

async function main() {
  const [deployer, member1, member2] = await ethers.getSigners();

  console.log("Deployer:", deployer.address);

  const Treasury = await ethers.getContractFactory("Treasury");
  const treasury = await Treasury.deploy(deployer.address);
  await treasury.deployed();
  console.log("Treasury deployed:", treasury.address);

  const Timelock = await ethers.getContractFactory("Timelock");
  const timelock = await Timelock.deploy(deployer.address);
  await timelock.deployed();
  console.log("Timelock deployed:", timelock.address);

  const minProposalPower = 1;
  const DAOGovernance = await ethers.getContractFactory("DAOGovernance");
  const governance = await DAOGovernance.deploy(
    deployer.address,
    treasury.address,
    timelock.address,
    minProposalPower
  );
  await governance.deployed();
  console.log("Governance deployed:", governance.address);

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

  console.log("Deployment complete");
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
