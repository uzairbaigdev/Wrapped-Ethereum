// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import { IWrappedEther } from "./interfaces/IWrappedEther.sol";

/// @title WrappedEther (WETH)
/// @author Uzair Baig
/// @notice Wrapped Ether: an ERC-20 token backed 1:1 by ETH held in this contract.
/// @dev ETH is the native currency of Ethereum and does not implement the
///      ERC-20 interface, which makes it awkward to use in DeFi protocols
///      that expect ERC-20 tokens. This contract wraps ETH into an ERC-20:
///
///      - {deposit} (or simply sending ETH to this contract) mints WETH 1:1.
///      - {withdraw} burns WETH and returns the same amount of ETH.
///
///      Following the original WETH9 design, {totalSupply} is not tracked in
///      storage; it returns `address(this).balance`, i.e. the total ETH held
///      by the contract. Every WETH in circulation is therefore backed by
///      exactly 1 wei of ETH. (ETH force-sent to this contract, e.g. via
///      `selfdestruct`, would raise `totalSupply` without minting WETH to
///      anyone; that surplus can never be withdrawn and harms no holder.)
///
///      There is no owner, no admin key, no pause switch, and no upgrade
///      mechanism: the wrapping rules can never change.
contract WrappedEther is IWrappedEther {
    // ---------------------------------------------------------------------
    // ERC-20 metadata and state
    // ---------------------------------------------------------------------

    string public constant name = "Wrapped Ether";
    string public constant symbol = "WETH";
    uint8 public constant decimals = 18;

    mapping(address account => uint256) public balanceOf;
    mapping(address account => mapping(address spender => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    // ---------------------------------------------------------------------
    // Errors
    // ---------------------------------------------------------------------

    error ZeroAddress();
    error ZeroAmount();
    error InsufficientBalance();
    error InsufficientAllowance();
    error EthTransferFailed();
    error ReentrantCall();

    /// @dev Reentrancy lock for {withdraw}, the only function that sends ETH out.
    uint256 private _lock = 1;

    modifier nonReentrant() {
        if (_lock != 1) revert ReentrantCall();
        _lock = 2;
        _;
        _lock = 1;
    }

    // ---------------------------------------------------------------------
    // Wrap / unwrap
    // ---------------------------------------------------------------------

    /// @notice Total WETH supply, equal to the ETH held by this contract.
    /// @dev WETH9 style: supply is derived from the contract balance instead
    ///      of being tracked in storage, so it can never drift out of sync
    ///      with the ETH actually backing the token.
    function totalSupply() public view returns (uint256) {
        return address(this).balance;
    }

    /// @inheritdoc IWrappedEther
    function deposit() public payable override {
        if (msg.value == 0) revert ZeroAmount();
        balanceOf[msg.sender] += msg.value;
        emit Deposit(msg.sender, msg.value);
        emit Transfer(address(0), msg.sender, msg.value);
    }

    /// @inheritdoc IWrappedEther
    /// @dev Checks-effects-interactions: the caller's balance is debited
    ///      before any ETH is sent, and a reentrancy lock guards the payout,
    ///      so a malicious receiver cannot withdraw more than its balance.
    function withdraw(uint256 wad) external override nonReentrant {
        if (wad == 0) revert ZeroAmount();
        if (balanceOf[msg.sender] < wad) revert InsufficientBalance();

        // Effects first: burn the WETH before sending ETH.
        balanceOf[msg.sender] -= wad;
        emit Withdrawal(msg.sender, wad);
        emit Transfer(msg.sender, address(0), wad);

        // Interaction last. If the payout fails, the whole call reverts and
        // the burn above is rolled back, so no WETH is ever lost.
        // forge-lint: disable-next-line(reentrancy-eth) -- balance already debited and lock held
        (bool success,) = msg.sender.call{ value: wad }("");
        if (!success) revert EthTransferFailed();
    }

    /// @notice Plain ETH transfers wrap automatically, exactly like {deposit}.
    receive() external payable {
        deposit();
    }

    /// @notice Calls with ETH but no matching function also wrap, like WETH9.
    /// @dev A zero-value call to an unknown function reverts via {deposit}.
    fallback() external payable {
        deposit();
    }

    // ---------------------------------------------------------------------
    // ERC-20
    // ---------------------------------------------------------------------

    function transfer(address to, uint256 value) external returns (bool) {
        _transfer(msg.sender, to, value);
        return true;
    }

    function approve(address spender, uint256 value) external returns (bool) {
        if (spender == address(0)) revert ZeroAddress();
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        // An infinite (max uint256) allowance is never decremented.
        if (allowed != type(uint256).max) {
            if (allowed < value) revert InsufficientAllowance();
            allowance[from][msg.sender] = allowed - value;
        }
        _transfer(from, to, value);
        return true;
    }

    function _transfer(address from, address to, uint256 value) internal {
        if (to == address(0)) revert ZeroAddress();
        if (balanceOf[from] < value) revert InsufficientBalance();
        balanceOf[from] -= value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
    }
}
