const { buildModule } = require("@nomicfoundation/hardhat-ignition/modules");

module.exports = buildModule("ResiBoardModule", (m) => {
    const resiBoard = m.contract("ResiBoard");
    return { resiBoard };
});