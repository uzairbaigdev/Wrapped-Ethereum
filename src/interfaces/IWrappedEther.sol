// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

/// @title IWrappedEther
/// @notice Interface for Wrapped Ether (WETH): an ERC-20 token backed 1:1 by ETH.
/// @dev ETH itself predates the ERC-20 standard, so it cannot be used where an
///      ERC-20 interface is expected (DEX pools, lending markets, etc.).
///      Wrapping solves this: send ETH to {deposit} and receive the same
///      amount of WETH; burn WETH with {withdraw} to get the ETH back.
interface IWrappedEther {
    /// @notice Emitted when ETH is wrapped into WETH.
    /// @param dst Account credited with the newly minted WETH.
    /// @param wad Amount of ETH deposited (and WETH minted), in wei.
    event Deposit(address indexed dst, uint256 wad);

    /// @notice Emitted when WETH is unwrapped back into ETH.
    /// @param src Account whose WETH was burned.
    /// @param wad Amount of WETH burned (and ETH returned), in wei.
    event Withdrawal(address indexed src, uint256 wad);

    /// @notice Wrap ETH into WETH at a 1:1 rate.
    /// @dev Mints `msg.value` WETH to the caller. Sending ETH directly to the
    ///      contract (plain transfer) has the same effect via `receive()`.
    function deposit() external payable;

    /// @notice Unwrap WETH back into ETH at a 1:1 rate.
    /// @dev Burns `wad` of the caller's WETH and sends `wad` wei of ETH back.
    /// @param wad Amount of WETH to burn, in wei.
    function withdraw(uint256 wad) external;
}
