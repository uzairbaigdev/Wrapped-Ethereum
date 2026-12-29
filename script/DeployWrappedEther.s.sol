// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import { WrappedEther } from "../src/WrappedEther.sol";

/// @dev Minimal subset of Foundry's cheatcode interface, declared locally so
///      this project has zero external dependencies.
interface Vm {
    function startBroadcast() external;
    function stopBroadcast() external;
}

/// @title DeployWrappedEther
/// @notice Deploys WrappedEther (WETH). No constructor arguments: name,
///         symbol, and decimals are fixed, and supply starts at zero —
///         WETH is minted only when someone deposits ETH.
/// @dev Usage (local Anvil):
///        anvil
///        forge script script/DeployWrappedEther.s.sol:DeployWrappedEther \
///          --rpc-url http://127.0.0.1:8545 \
///          --private-key <ANVIL_PRIVATE_KEY> --broadcast
///
///      Usage (Sepolia):
///        forge script script/DeployWrappedEther.s.sol:DeployWrappedEther \
///          --rpc-url $SEPOLIA_RPC_URL --private-key $PRIVATE_KEY --broadcast
contract DeployWrappedEther {
    Vm internal constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    function run() external returns (WrappedEther weth) {
        vm.startBroadcast();
        weth = new WrappedEther();
        vm.stopBroadcast();
    }
}
