// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";
import {BlindBidFactory} from "../src/BlindBid.sol";

/// Deploy factory + one escrowed demo tender:
/// BUDGET_CAP=1000 DURATION_SECONDS=2160000 ESCROW_WEI=20000000000000 \
/// forge script script/Deploy.s.sol --rpc-url https://data-seed-prebsc-1-s1.bnbchain.org:8545 \
///   --broadcast --gas-price 100000000 --account <keystore>
contract Deploy is Script {
    function run() external {
        uint32 cap = uint32(vm.envOr("BUDGET_CAP", uint256(1000)));
        uint256 duration = vm.envOr("DURATION_SECONDS", uint256(25 days));
        uint256 escrow = vm.envOr("ESCROW_WEI", uint256(0));
        vm.startBroadcast();
        BlindBidFactory factory = new BlindBidFactory();
        address tender = factory.createTender{value: escrow}(cap, duration);
        vm.stopBroadcast();
        console.log("BlindBidFactory deployed:", address(factory));
        console.log("Demo tender:", tender);
    }
}
