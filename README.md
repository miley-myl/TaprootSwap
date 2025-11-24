# TaprootSwap

An automated market maker (AMM) pool leveraging Taproot features for efficient synthetic Bitcoin bridging and specialized swaps on the Stacks blockchain.

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Technical Specifications](#technical-specifications)
- [Installation](#installation)
- [Usage](#usage)
- [Contract Functions](#contract-functions)
- [Deployment](#deployment)
- [Security](#security)
- [License](#license)

## Overview

TaprootSwap is a decentralized exchange protocol built on Stacks that implements constant product AMM mechanics. It enables permissionless token swaps and liquidity provision with built-in fee structures and administrative controls.

## Features

- **Multi-Pool Support**: Create and manage multiple liquidity pools for different token pairs
- **Constant Product AMM**: Uses the x*y=k formula for price discovery
- **LP Token Minting**: Fungible LP tokens (taproot-lp) represent liquidity provider shares
- **Fee System**: 0.30% swap fee with 5% protocol fee share
- **Slippage Protection**: Built-in minimum output enforcement for swaps and liquidity operations
- **Deadline Protection**: Transaction deadline support to prevent stale transactions
- **Price Impact Calculation**: On-chain price impact estimation for swaps
- **Admin Controls**: Pause functionality and configurable fee recipient
- **Token Pair Sorting**: Automatic canonical ordering of token pairs

## Technical Specifications

| Parameter | Value |
|-----------|-------|
| Blockchain | Stacks |
| Language | Clarity |
| Version | 1.0.0 |
| Swap Fee | 0.30% (30 basis points) |
| Protocol Fee Share | 5% of swap fees |
| Precision | 1,000,000 (10^6) |
| LP Token | taproot-lp (fungible) |

### Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u100 | ERR-NOT-AUTHORIZED | Caller not authorized for operation |
| u101 | ERR-POOL-NOT-INITIALIZED | Pool does not exist |
| u102 | ERR-POOL-ALREADY-INITIALIZED | Pool already exists for token pair |
| u103 | ERR-INSUFFICIENT-LIQUIDITY | Not enough liquidity in pool |
| u104 | ERR-INVALID-AMOUNT | Invalid amount specified |
| u105 | ERR-SLIPPAGE-EXCEEDED | Output below minimum threshold |
| u106 | ERR-ZERO-AMOUNT | Zero amount not allowed |
| u107 | ERR-TRANSFER-FAILED | Token transfer failed |
| u108 | ERR-INVALID-POOL | Invalid pool specified |
| u109 | ERR-SAME-TOKEN | Cannot create pool with same token |
| u110 | ERR-DEADLINE-EXPIRED | Transaction deadline passed |

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) - Clarity development environment
- [Stacks CLI](https://docs.stacks.co/docs/stacks-cli) (optional, for deployment)

### Setup

1. Clone the repository:
```bash
git clone https://github.com/your-username/TaprootSwap.git
cd TaprootSwap
```

2. Install dependencies:
```bash
cd TaprootSwap_contract
clarinet requirements
```

3. Run tests:
```bash
clarinet test
```

4. Check contract syntax:
```bash
clarinet check
```

## Usage

### Creating a Liquidity Pool

```clarity
(contract-call? .TaprootSwap create-pool
    'SP2C2YFP12AJZB4MABJBAJ55XECVS7E4PMMZ89YZR.token-a
    'SP2C2YFP12AJZB4MABJBAJ55XECVS7E4PMMZ89YZR.token-b
    u1000000  ;; initial token-a amount
    u1000000  ;; initial token-b amount
)
```

### Adding Liquidity

```clarity
(contract-call? .TaprootSwap add-liquidity
    u0          ;; pool-id
    u100000     ;; amount-x
    u100000     ;; amount-y
    u99000      ;; min-lp-tokens (slippage protection)
)
```

### Removing Liquidity

```clarity
(contract-call? .TaprootSwap remove-liquidity
    u0          ;; pool-id
    u50000      ;; lp-amount to burn
    u45000      ;; min-x returned
    u45000      ;; min-y returned
)
```

### Swapping Tokens

Swap token X for token Y:
```clarity
(contract-call? .TaprootSwap swap-x-for-y
    u0          ;; pool-id
    u10000      ;; amount-in
    u9500       ;; min-amount-out (slippage protection)
    u100000     ;; deadline (block height)
)
```

Swap token Y for token X:
```clarity
(contract-call? .TaprootSwap swap-y-for-x
    u0          ;; pool-id
    u10000      ;; amount-in
    u9500       ;; min-amount-out
    u100000     ;; deadline
)
```

### Querying Pool Information

```clarity
;; Get pool details
(contract-call? .TaprootSwap get-pool u0)

;; Get swap quote (X to Y)
(contract-call? .TaprootSwap get-swap-x-to-y-quote u0 u10000)

;; Get swap quote (Y to X)
(contract-call? .TaprootSwap get-swap-y-to-x-quote u0 u10000)

;; Get price impact
(contract-call? .TaprootSwap get-price-impact u0 u10000 true)

;; Get LP balance
(contract-call? .TaprootSwap get-lp-balance u0 tx-sender)

;; Get pool ID for token pair
(contract-call? .TaprootSwap get-pool-id
    'SP2C2YFP12AJZB4MABJBAJ55XECVS7E4PMMZ89YZR.token-a
    'SP2C2YFP12AJZB4MABJBAJ55XECVS7E4PMMZ89YZR.token-b
)
```

## Contract Functions

### Public Functions

#### Pool Management

| Function | Description | Parameters |
|----------|-------------|------------|
| `create-pool` | Create a new liquidity pool | `token-x`, `token-y`, `initial-x`, `initial-y` |
| `add-liquidity` | Add liquidity to existing pool | `pool-id`, `amount-x`, `amount-y`, `min-lp-tokens` |
| `remove-liquidity` | Remove liquidity from pool | `pool-id`, `lp-amount`, `min-x`, `min-y` |

#### Swap Functions

| Function | Description | Parameters |
|----------|-------------|------------|
| `swap-x-for-y` | Swap token X for token Y | `pool-id`, `amount-in`, `min-amount-out`, `deadline` |
| `swap-y-for-x` | Swap token Y for token X | `pool-id`, `amount-in`, `min-amount-out`, `deadline` |

#### Admin Functions

| Function | Description | Parameters |
|----------|-------------|------------|
| `collect-protocol-fees` | Collect accumulated fees | `pool-id` |
| `set-fee-recipient` | Set protocol fee recipient | `new-recipient` |
| `set-paused` | Pause/unpause contract | `new-paused` |

### Read-Only Functions

| Function | Description | Parameters |
|----------|-------------|------------|
| `get-pool` | Get pool information | `pool-id` |
| `get-pool-id` | Get pool ID for token pair | `token-x`, `token-y` |
| `get-lp-balance` | Get user's LP balance | `pool-id`, `owner` |
| `get-swap-x-to-y-quote` | Get expected output (X to Y) | `pool-id`, `amount-in` |
| `get-swap-y-to-x-quote` | Get expected output (Y to X) | `pool-id`, `amount-in` |
| `get-pool-count` | Get total number of pools | none |
| `get-protocol-fees` | Get accumulated protocol fees | `pool-id` |
| `is-paused` | Check if contract is paused | none |
| `get-price-impact` | Calculate price impact | `pool-id`, `amount-in`, `is-x-to-y` |

## Deployment

### Local Development (Clarinet)

1. Start a local Devnet:
```bash
cd TaprootSwap_contract
clarinet integrate
```

2. Deploy contracts:
```bash
clarinet deploy
```

### Testnet Deployment

1. Configure your deployment in `Clarinet.toml`

2. Generate deployment plan:
```bash
clarinet deployments generate --testnet
```

3. Apply deployment:
```bash
clarinet deployments apply --testnet
```

### Mainnet Deployment

1. Ensure thorough testing on testnet

2. Generate mainnet deployment:
```bash
clarinet deployments generate --mainnet
```

3. Review the deployment plan carefully

4. Apply deployment:
```bash
clarinet deployments apply --mainnet
```

### Post-Deployment

After deployment, the contract owner should:

1. Verify contract deployment on explorer
2. Set appropriate fee recipient if different from deployer
3. Monitor initial pool creations
4. Consider time-lock mechanisms for admin functions

## Security

### Security Considerations

1. **Access Control**: Admin functions are restricted to `CONTRACT-OWNER` (deployer address)
2. **Reentrancy**: Clarity's design prevents reentrancy attacks by default
3. **Integer Overflow**: Clarity has built-in overflow protection
4. **Slippage Protection**: All swap and liquidity functions include minimum output parameters
5. **Deadline Protection**: Swap functions include deadline parameters to prevent stale transactions
6. **Pause Mechanism**: Contract can be paused in case of emergency

### Best Practices for Users

- Always set reasonable slippage tolerances
- Use appropriate deadlines for transactions
- Verify pool addresses before interacting
- Check price impact before large swaps
- Monitor LP positions for impermanent loss

### Audit Status

This contract has not been audited. Use at your own risk.

### Known Limitations

- No flash loan protection
- No oracle integration for price verification
- LP tokens are not transferable between pools
- Single-hop swaps only (no routing)

### Reporting Security Issues

If you discover a security vulnerability, please report it responsibly by contacting the project maintainers directly rather than creating a public issue.

## License

This project is open source. See the LICENSE file for details.

---

## Contributing

Contributions are welcome. Please ensure:

1. All tests pass
2. Code follows Clarity best practices
3. Documentation is updated
4. Changes are thoroughly tested on testnet before mainnet proposals

## Resources

- [Stacks Documentation](https://docs.stacks.co/)
- [Clarity Language Reference](https://docs.stacks.co/docs/clarity/)
- [Clarinet Documentation](https://docs.hiro.so/clarinet)
