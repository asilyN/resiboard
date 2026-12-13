import hre from "hardhat";

async function main() {
  const { ethers } = await hre.network.connect();
  const resiBoard = await ethers.deployContract("ResiBoard");
  await resiBoard.waitForDeployment();

  console.log("ResiBoard deployed to:", await resiBoard.getAddress());
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});