***REMOVED*** Solidity & Smart Contract Rules for SupaDex

***REMOVED******REMOVED*** 1. Compiler & EVM Configuration
- **Solidity Version**: `pragma solidity ^0.8.26;`
- **EVM Target**: `cancun` (Enabled for EIP-1153 `TSTORE` / `TLOAD`)
- **Via-IR**: `via_ir = true`
- **Optimizer Runs**: `1_000_000`

---

***REMOVED******REMOVED*** 2. Directory Architecture & Layering Rules

```
contract/
├── core/                        ***REMOVED*** Upgradeable Singletons, Math Execution Engines, Vault
├── periphery/                   ***REMOVED*** Routers, PositionManager, Quoter
├── interfaces/                  ***REMOVED*** Pure interfaces (prefix: 'I')
├── errors/                      ***REMOVED*** Zero-gas Custom Errors
├── events/                      ***REMOVED*** Decoupled Event emission interfaces
├── libraries/                   ***REMOVED*** Stateless Assembly & Pure Math Libraries
├── types/                       ***REMOVED*** User Defined Value Types
└── plugins/                     ***REMOVED*** Native & External Hooks
```

---

***REMOVED******REMOVED*** 3. Coding Guidelines

***REMOVED******REMOVED******REMOVED*** 3.1 Custom Errors vs Require Strings
- **Forbidden**: `require(x > 0, "Amount must be positive");`
- **Required**: `if (x == 0) revert VaultErrors.ZeroAmount();`

***REMOVED******REMOVED******REMOVED*** 3.2 Types & Wrappers
- Use `Currency` for token addresses (where `Currency.wrap(address(0))` represents native ETH).
- Use `BalanceDelta` for token deltas (`amount0` and `amount1` packed into an `int256`).
- Use `PoolId` (keccak256 hash of `PoolKey`) as mapping keys.

***REMOVED******REMOVED******REMOVED*** 3.3 Flash Accounting & Transient Storage
- Use `TransientStorageLib` for managing transient deltas and reentrancy locks.
- Never store temporary flash swap deltas in persistent warm storage.

***REMOVED******REMOVED******REMOVED*** 3.4 Upgradeability Pattern
- Core singleton contracts use the OpenZeppelin UUPS (Universal Upgradeable Proxy Standard) pattern with storage gaps and explicit initialization controls (`_disableInitializers()`).
