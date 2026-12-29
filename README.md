# Wrapped Ethereum (WETH)

A clean, dependency-free **Foundry + Solidity** implementation of **Wrapped
Ether (WETH)** — an ERC-20 token backed 1:1 by ETH, in the style of the
original WETH9 contract.

> **Saylani Bootcamp — Assignment #17 · Wrapped Ethereum** (assigned 12/10/2026)
> Author: [Uzair Baig](https://github.com/uzairbaigdev)

## What is Wrapped Ether, and why does it exist?

ETH is Ethereum's native currency, but it predates the
[ERC-20](https://eips.ethereum.org/EIPS/eip-20) token standard and does not
implement its interface. That makes ETH awkward to use in DeFi protocols —
DEX pools, lending markets, vaults — that are built to handle ERC-20 tokens
uniformly (`transfer`, `approve`, `transferFrom`, `balanceOf`, …).

**Wrapping** solves this. You send ETH to this contract and receive the same
amount of **WETH**, a standard ERC-20 token. WETH is always redeemable 1:1:
burn it at any time to get your ETH back. The price never changes — 1 WETH is
always exactly 1 ETH.

## How deposit / withdraw works

```text
                    deposit()  /  send ETH
   User  ───────────────────────────────────▶  WrappedEther contract
         ◀───────────────────────────────────        holds the ETH,
                    mint WETH 1:1                    totalSupply = ETH held

                    withdraw(wad)
   User  ───────────────────────────────────▶  WrappedEther contract
         ◀───────────────────────────────────
                    burn WETH, return ETH 1:1
```

| Action | How | Result |
| --- | --- | --- |
| **Wrap** | Call `deposit()` with ETH, or simply send ETH to the contract | You are minted WETH equal to the ETH sent |
| **Unwrap** | Call `withdraw(wad)` | `wad` of your WETH is burned and `wad` wei of ETH is sent back |
| **Use as ERC-20** | `transfer` / `approve` / `transferFrom` | WETH moves like any ERC-20 token |

Example: deposit 2 ETH → receive 2 WETH. Later, withdraw 0.5 WETH → receive
0.5 ETH back, keeping 1.5 WETH.

## Features

- ✅ `deposit()` payable — mints WETH 1:1 with the ETH sent
- ✅ `receive()` and `fallback()` — plain ETH transfers wrap automatically
- ✅ `withdraw(wad)` — burns WETH and returns ETH 1:1
- ✅ Full ERC-20 surface: `transfer`, `approve`, `transferFrom`,
  `balanceOf`, `allowance`, `totalSupply`, `name`, `symbol`, `decimals`
- ✅ `totalSupply()` returns the ETH held by the contract (WETH9 style), so
  supply can never drift out of sync with the backing
- ✅ Infinite (`type(uint256).max`) allowance is never decremented
- ✅ `Deposit` / `Withdrawal` events, plus ERC-20 `Transfer` / `Approval`
- ✅ Custom errors, complete NatSpec documentation, zero external dependencies
- ✅ No owner, no admin key, no pause, no upgrades — the rules can never change
- ✅ 18 Foundry tests, including a reentrancy-attack test

## Project structure

```text
Wrapped-Ethereum/
├── src/
│   ├── WrappedEther.sol            # WETH implementation
│   └── interfaces/
│       └── IWrappedEther.sol       # Deposit/withdraw interface
├── test/
│   └── WrappedEther.t.sol          # 18 Foundry tests (+ attacker helpers)
├── script/
│   └── DeployWrappedEther.s.sol    # Deployment script
├── foundry.toml
└── README.md
```

## Security notes

- **Backing:** every WETH is minted only against ETH received in the same
  call, and `totalSupply()` is defined as the contract's ETH balance, so the
  token is always fully backed 1:1.
- **Reentrancy:** `withdraw` follows checks-effects-interactions — your WETH
  balance is debited *before* any ETH is sent — and is additionally guarded
  by a reentrancy lock. A malicious receiver contract that tries to re-enter
  `withdraw` mid-payout cannot extract more than its own balance (covered by
  `test_Withdraw_ReentrancyCannotDrain`).
- **Failed payouts:** if the ETH transfer in `withdraw` fails (e.g. the
  receiver rejects ETH), the whole call reverts and the burn is rolled back,
  so no WETH is ever lost.
- **Zero amounts / zero address:** zero-value deposits and withdrawals, and
  transfers or approvals to the zero address, revert with custom errors.
- **Force-sent ETH:** ETH forced into the contract (e.g. via `selfdestruct`)
  raises `totalSupply()` without minting WETH to anyone, exactly as in WETH9.
  That surplus can never be withdrawn and does not affect any holder's
  ability to redeem 1:1.

> ⚠️ This is an educational implementation for a bootcamp assignment. It has
> not been audited — do not use it to custody real funds. For production,
> use the canonical WETH9 contract.

## Quick start

### Prerequisites

- [Foundry](https://book.getfoundry.sh/getting-started/installation)

### Build and test

```bash
git clone https://github.com/uzairbaigdev/Wrapped-Ethereum.git
cd Wrapped-Ethereum
forge build
forge test -vvv
```

Expected result: **18 tests passed, 0 failed.**

### Deploy locally (Anvil)

```bash
anvil   # in a separate terminal

forge script script/DeployWrappedEther.s.sol:DeployWrappedEther \
  --rpc-url http://127.0.0.1:8545 \
  --private-key <ANVIL_PRIVATE_KEY> \
  --broadcast
```

The contract takes no constructor arguments: name, symbol, and decimals are
fixed, and supply starts at zero — WETH is minted only when someone deposits.

### Deploy to Sepolia

```bash
forge script script/DeployWrappedEther.s.sol:DeployWrappedEther \
  --rpc-url $SEPOLIA_RPC_URL \
  --private-key $PRIVATE_KEY \
  --broadcast
```

### Try it with Cast

```bash
# Wrap 1 ETH
cast send <WETH_ADDRESS> "deposit()" --value 1ether \
  --rpc-url http://127.0.0.1:8545 --private-key <PRIVATE_KEY>

# Check your WETH balance
cast call <WETH_ADDRESS> "balanceOf(address)(uint256)" <YOUR_ADDRESS> \
  --rpc-url http://127.0.0.1:8545

# Unwrap 0.5 WETH back to ETH
cast send <WETH_ADDRESS> "withdraw(uint256)" 500000000000000000 \
  --rpc-url http://127.0.0.1:8545 --private-key <PRIVATE_KEY>
```

## Tech stack

- **Solidity** 0.8.26
- **Foundry** (Forge build/test, Anvil, deploy scripts)
- **ERC-20** token standard, WETH9-style wrapping

## License

[MIT](./LICENSE)
