// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";
import {BlindBid} from "../src/BlindBid.sol";

/// Deploy: BUDGET_CAP=1000 DURATION_SECONDS=604800 forge script script/Deploy.s.sol --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 --broadcast --account <keystore>
contract Deploy is Script {
    function run() external {
        uint32 cap = uint32(vm.envOr("BUDGET_CAP", uint256(1000)));
        uint256 duration = vm.envOr("DURATION_SECONDS", uint256(7 days));
        vm.startBroadcast();
        BlindBid blindBid = new BlindBid(cap, duration);
        vm.stopBroadcast();
        console.log("BlindBid deployed:", address(blindBid));
    }
}
