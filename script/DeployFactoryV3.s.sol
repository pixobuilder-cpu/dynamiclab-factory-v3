// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console} from "forge-std/Script.sol";
import {DynamicLabFactoryV3} from "../src/DynamicLabFactoryV3.sol";

contract DeployFactoryV3 is Script {
    address constant ERC8004_REGISTRY = 0x8004A169FB4a3325136EB29fA0ceB6D2e539a432;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        string memory irysGw = vm.envString("INIT_IRYS_GW");
        string memory ipfsGw = vm.envString("INIT_IPFS_GW");

        vm.startBroadcast(deployerPrivateKey);
DynamicLabFactoryV3 factory = new DynamicLabFactoryV3(ERC8004_REGISTRY, irysGw, ipfsGw);
vm.stopBroadcast();
console.log("DynamicLabFactoryV3 Autonomous deployed at:", address(factory));
}
}
