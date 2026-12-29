// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import { WrappedEther } from "../src/WrappedEther.sol";

/// @dev Minimal subset of Foundry's cheatcode interface, declared locally so
///      this project has zero external dependencies.
interface Vm {
    function deal(address account, uint256 newBalance) external;
    function prank(address msgSender) external;
    function expectRevert(bytes4 revertData) external;
}

/// @dev Malicious receiver that tries to re-enter `withdraw` while being paid.
contract ReentrancyAttacker {
    WrappedEther public immutable weth;
    uint256 public reentryAttempts;

    constructor(WrappedEther weth_) {
        weth = weth_;
    }

    function deposit() external payable {
        weth.deposit{ value: msg.value }();
    }

    function attack(uint256 wad) external {
        weth.withdraw(wad);
    }

    receive() external payable {
        if (reentryAttempts < 3) {
            reentryAttempts++;
            // Try to withdraw again mid-payout; swallow the expected revert
            // so the outer withdrawal can still complete.
            try weth.withdraw(1 ether) { } catch { }
        }
    }
}

/// @dev Receiver that always rejects incoming ETH.
contract EthRejecter {
    WrappedEther public immutable weth;

    constructor(WrappedEther weth_) {
        weth = weth_;
    }

    function deposit() external payable {
        weth.deposit{ value: msg.value }();
    }

    function withdraw(uint256 wad) external {
        weth.withdraw(wad);
    }

    receive() external payable {
        revert("no ETH accepted");
    }
}

/// @title WrappedEtherTest
/// @notice Tests for wrapping/unwrapping ETH 1:1, ERC-20 behavior, supply
///         accounting, and reentrancy safety.
contract WrappedEtherTest {
    Vm internal constant vm = Vm(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);

    WrappedEther internal weth;
    address internal alice = address(0xA11CE);
    address internal bob = address(0xB0B);
    address internal relayer = address(0x9E1A7E9);

    function setUp() public {
        weth = new WrappedEther();
        vm.deal(alice, 100 ether);
        vm.deal(bob, 100 ether);
        vm.deal(address(this), 100 ether);
    }

    function _assertEq(uint256 a, uint256 b, string memory message) internal pure {
        require(a == b, message);
    }

    function _assertTrue(bool condition, string memory message) internal pure {
        require(condition, message);
    }

    // ---------------------------------------------------------------------
    // Deposit / wrap
    // ---------------------------------------------------------------------

    function test_Metadata() public view {
        _assertTrue(keccak256(bytes(weth.name())) == keccak256(bytes("Wrapped Ether")), "name");
        _assertTrue(keccak256(bytes(weth.symbol())) == keccak256(bytes("WETH")), "symbol");
        _assertEq(weth.decimals(), 18, "decimals");
        _assertEq(weth.totalSupply(), 0, "initial supply");
    }

    function test_Deposit_MintsOneToOne() public {
        vm.prank(alice);
        weth.deposit{ value: 5 ether }();

        _assertEq(weth.balanceOf(alice), 5 ether, "alice WETH balance");
        _assertEq(address(weth).balance, 5 ether, "ETH held by contract");
        _assertEq(weth.totalSupply(), 5 ether, "total supply");
        _assertEq(alice.balance, 95 ether, "alice ETH spent");
    }

    function test_Deposit_PlainEthTransferWraps() public {
        vm.prank(alice);
        (bool success,) = address(weth).call{ value: 3 ether }("");
        _assertTrue(success, "plain transfer succeeds");
        _assertEq(weth.balanceOf(alice), 3 ether, "alice credited via receive()");
    }

    function test_Deposit_FallbackWraps() public {
        vm.prank(alice);
        (bool success,) = address(weth).call{ value: 2 ether }(hex"deadbeef");
        _assertTrue(success, "fallback call succeeds");
        _assertEq(weth.balanceOf(alice), 2 ether, "alice credited via fallback()");
    }

    function test_Deposit_ZeroAmountReverts() public {
        vm.prank(alice);
        vm.expectRevert(WrappedEther.ZeroAmount.selector);
        weth.deposit{ value: 0 }();
    }

    // ---------------------------------------------------------------------
    // Withdraw / unwrap
    // ---------------------------------------------------------------------

    function test_Withdraw_BurnsAndReturnsEth() public {
        vm.prank(alice);
        weth.deposit{ value: 5 ether }();

        vm.prank(alice);
        weth.withdraw(2 ether);

        _assertEq(weth.balanceOf(alice), 3 ether, "alice WETH after withdraw");
        _assertEq(alice.balance, 97 ether, "alice ETH returned");
        _assertEq(weth.totalSupply(), 3 ether, "supply shrinks with ETH held");
    }

    function test_Withdraw_MoreThanBalanceReverts() public {
        vm.prank(alice);
        weth.deposit{ value: 1 ether }();

        vm.prank(alice);
        vm.expectRevert(WrappedEther.InsufficientBalance.selector);
        weth.withdraw(2 ether);
    }

    function test_Withdraw_ZeroAmountReverts() public {
        vm.prank(alice);
        weth.deposit{ value: 1 ether }();

        vm.prank(alice);
        vm.expectRevert(WrappedEther.ZeroAmount.selector);
        weth.withdraw(0);
    }

    function test_Withdraw_RejectedPayoutRevertsAndKeepsBalance() public {
        EthRejecter rejecter = new EthRejecter(weth);
        rejecter.deposit{ value: 1 ether }();
        _assertEq(weth.balanceOf(address(rejecter)), 1 ether, "rejecter holds WETH");

        vm.expectRevert(WrappedEther.EthTransferFailed.selector);
        rejecter.withdraw(1 ether);

        // The failed payout rolled the burn back: no WETH was lost.
        _assertEq(weth.balanceOf(address(rejecter)), 1 ether, "WETH balance intact");
        _assertEq(weth.totalSupply(), 1 ether, "ETH still held");
    }

    function test_Withdraw_ReentrancyCannotDrain() public {
        // Alice provides a large pool of backing ETH.
        vm.prank(alice);
        weth.deposit{ value: 10 ether }();

        ReentrancyAttacker attacker = new ReentrancyAttacker(weth);
        attacker.deposit{ value: 1 ether }();
        _assertEq(weth.balanceOf(address(attacker)), 1 ether, "attacker holds 1 WETH");

        // Attacker withdraws its 1 ether and tries to re-enter mid-payout.
        attacker.attack(1 ether);

        _assertTrue(attacker.reentryAttempts() > 0, "reentry was attempted");
        _assertEq(address(attacker).balance, 1 ether, "attacker got only its own ETH");
        _assertEq(weth.balanceOf(address(attacker)), 0, "attacker WETH fully burned");
        _assertEq(weth.balanceOf(alice), 10 ether, "alice WETH untouched");
        _assertEq(weth.totalSupply(), 10 ether, "alice backing still held");

        // Alice can still unwrap everything afterwards.
        vm.prank(alice);
        weth.withdraw(10 ether);
        _assertEq(alice.balance, 100 ether, "alice made whole");
        _assertEq(weth.totalSupply(), 0, "contract emptied");
    }

    // ---------------------------------------------------------------------
    // ERC-20
    // ---------------------------------------------------------------------

    function test_Transfer() public {
        vm.prank(alice);
        weth.deposit{ value: 5 ether }();

        vm.prank(alice);
        weth.transfer(bob, 2 ether);

        _assertEq(weth.balanceOf(alice), 3 ether, "alice after transfer");
        _assertEq(weth.balanceOf(bob), 2 ether, "bob after transfer");
    }

    function test_Transfer_InsufficientBalanceReverts() public {
        vm.prank(alice);
        weth.deposit{ value: 1 ether }();

        vm.prank(alice);
        vm.expectRevert(WrappedEther.InsufficientBalance.selector);
        weth.transfer(bob, 2 ether);
    }

    function test_Transfer_ZeroAddressReverts() public {
        vm.prank(alice);
        weth.deposit{ value: 1 ether }();

        vm.prank(alice);
        vm.expectRevert(WrappedEther.ZeroAddress.selector);
        weth.transfer(address(0), 1 ether);
    }

    function test_ApproveAndTransferFrom_AllowanceDecremented() public {
        vm.prank(alice);
        weth.deposit{ value: 5 ether }();

        vm.prank(alice);
        weth.approve(relayer, 3 ether);
        _assertEq(weth.allowance(alice, relayer), 3 ether, "allowance set");

        vm.prank(relayer);
        weth.transferFrom(alice, bob, 2 ether);

        _assertEq(weth.balanceOf(bob), 2 ether, "bob received via transferFrom");
        _assertEq(weth.allowance(alice, relayer), 1 ether, "allowance decremented");
    }

    function test_TransferFrom_MaxAllowanceNotDecremented() public {
        vm.prank(alice);
        weth.deposit{ value: 5 ether }();

        vm.prank(alice);
        weth.approve(relayer, type(uint256).max);

        vm.prank(relayer);
        weth.transferFrom(alice, bob, 2 ether);

        _assertEq(weth.allowance(alice, relayer), type(uint256).max, "infinite allowance kept");
    }

    function test_TransferFrom_InsufficientAllowanceReverts() public {
        vm.prank(alice);
        weth.deposit{ value: 5 ether }();

        vm.prank(alice);
        weth.approve(relayer, 1 ether);

        vm.prank(relayer);
        vm.expectRevert(WrappedEther.InsufficientAllowance.selector);
        weth.transferFrom(alice, bob, 2 ether);
    }

    function test_Approve_ZeroAddressReverts() public {
        vm.prank(alice);
        vm.expectRevert(WrappedEther.ZeroAddress.selector);
        weth.approve(address(0), 1 ether);
    }

    // ---------------------------------------------------------------------
    // Supply accounting
    // ---------------------------------------------------------------------

    function test_TotalSupply_EqualsEthHeldAfterMixedOps() public {
        vm.prank(alice);
        weth.deposit{ value: 7 ether }();
        vm.prank(bob);
        weth.deposit{ value: 4 ether }();

        vm.prank(alice);
        weth.transfer(bob, 1 ether);
        vm.prank(bob);
        weth.withdraw(2 ether);
        vm.prank(alice);
        weth.withdraw(6 ether);

        // 7 + 4 deposited, 2 + 6 withdrawn => 3 ETH must remain.
        _assertEq(address(weth).balance, 3 ether, "ETH held");
        _assertEq(weth.totalSupply(), address(weth).balance, "supply == ETH held");
        _assertEq(weth.balanceOf(alice) + weth.balanceOf(bob), weth.totalSupply(), "balances sum to supply");
    }
}
