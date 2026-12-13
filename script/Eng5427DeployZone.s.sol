// SPDX-License-Identifier: MIT
pragma solidity ^0.8.13;

import {Script, console} from "forge-std/Script.sol";
import {FabricaMarketplaceZone} from "../src/FabricaMarketplaceZoneV2.sol";

/// @notice ENG-5427 mainnet zone deploy. The deployer key comes ONLY from the env var
/// MAINNET_API_WALLET_PRIVATE_KEY (read with vm.envUint), so it never appears in argv.
/// The constructor argument is fixed here, not passed on the command line.
/// @dev Historical record of an EOA-signed mainnet deploy; new mainnet deploys follow the Safe
/// multisig flow in DEPLOYMENT.md.
contract Eng5427DeployZoneScript is Script {
    /// @dev The oracle signer of the live zone 0x35768a81a4360d1Ca453D9EC6eD50aB04ABfEb9b.
    address internal constant ORACLE_SIGNER = 0x3fE51ba59dDA319d5Ac3Bf372993Ec0705dC62CB;

    function run(address expectedDeployer) external returns (FabricaMarketplaceZone zone) {
        require(block.chainid == 1, "chain id is not 1");
        uint256 key = vm.envUint("MAINNET_API_WALLET_PRIVATE_KEY");
        require(vm.addr(key) == expectedDeployer, "env key is not the expected deployer");
        address predicted = vm.computeCreateAddress(expectedDeployer, vm.getNonce(expectedDeployer));
        vm.startBroadcast(key);
        zone = new FabricaMarketplaceZone(ORACLE_SIGNER);
        vm.stopBroadcast();
        require(address(zone) == predicted, "address is not the predicted one");
        require(zone.oracleSigner() == ORACLE_SIGNER, "oracleSigner mismatch");
        require(zone.MAX_AGE() == 7 days, "MAX_AGE mismatch");
        console.log("FabricaMarketplaceZone deployed at:", address(zone));
        console.log("oracleSigner:", zone.oracleSigner());
    }
}
