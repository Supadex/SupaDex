***REMOVED*** SupaDex Architecture Specification (V1)

> **Implementation status (updated 2026-10-21, security-fix branch `fix/baseline-security-2026-10-21`).**
> The diagrams below describe the design intent. Where they differ, this box is authoritative for the code:
> - **SupaPoolManager is NOT upgradeable.** It is a plain contract with immutable engines; upgrading it means redeploying and migrating. Only `SupaVault` is upgradeable (UUPS behind an ERC1967 proxy, storage slots 0–6 plus a 43-slot `__gap`).
> - **No transient-storage fallback.** Flash accounting uses EIP-1153 `TSTORE/TLOAD` only; the contracts require a Cancun-compatible chain.
> - **Settlement is v4-style `sync → transfer → settle`** (ADR-0002). `settle` credits only what arrived since the caller's `sync`; native ETH is credited from `msg.value`. Unsolicited balance (donations, positive rebases) is surplus that only the vault owner can move, via `sweepSurplus`. Rebasing/fee-on-transfer tokens remain unsupported: a negative rebase leaves the vault holding less than `reservesOf`.
> - **`accountDelta` is PoolManager-only.** The vault owner has no path to credit itself (ADR-0005).
> - **Circuit breaker = withdraw-only.** When the vault, a pool or a curve is paused, swaps, donations, initializations and liquidity additions revert. Liquidity removals, fee collection and ERC-6909 claim withdrawals keep working.
> - **Plugin permissions are cached at pool initialization.** A plugin cannot change its own hooks later. If the permission read fails, `initialize` reverts. If a plugin is delisted, liquidity removal still works with all hooks skipped; adds and swaps revert.
> - **BinAMM pool creation is enabled** (`binAmmEnabled() == true`, ADR-0006, superseding the ADR-0004 gate). The engine is a real multi-bin engine (price moves bin to bin). On value-bearing chains the BIN curve starts **paused at genesis** (`DeploySupaDex.binPausedAtGenesis()` / `CircuitBreaker.pauseCurve(1)`); unpausing is a timelocked action requiring Jexi review and an external audit. (I-02 correction, 2026-11-26: earlier revisions of this file said BIN was disabled.)
> - **StableAMM** uses one Curve 2-coin invariant (Ann = 4A) for both D and Y. It reverts on non-convergence, rounds against the trader, and uses proportional LP shares with a 1,000-share first-deposit lock (ADR-0001). It requires equal token decimals and a hard-coded A = 100; decimal scaling and A-ramping are not implemented (SDX-013).
> - **The LVR surcharge applies only to CLAMM pools** (ADR-0003). The signal is the realised |Δtick| over the trailing 12 s window, so a constant tick means no surcharge. The signal is endogenous, so pool trades can manipulate it. It is not a CEX/fair-price oracle. Fee bounds are governance-only and capped at 10%.
> - **Anti-JIT vesting** evaluates the haircut on every liquidity modification, including additions. Adding liquidity restarts the position's residency clock.
> - No independent external audit has been performed.

***REMOVED******REMOVED*** 1. Executive Summary
**SupaDex** is a next-generation decentralized Automated Market Maker (AMM) engineered to surpass Uniswap V4. By addressing systemic flaws in current singleton and concentrated liquidity designs—notably Loss-Versus-Rebalancing (LVR), JIT liquidity exploitation, hook gas overhead, rigid non-upgradeable singletons, and multi-curve inflexibility—SupaDex establishes a high-performance, LVR-resistant, multi-curve exchange engine.

---

***REMOVED******REMOVED*** 2. Uniswap V4 Flaws & SupaDex Innovations

***REMOVED******REMOVED******REMOVED*** 2.1 Flaw Breakdown & Solutions

```
┌──────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                 UNISWAP V4 vs. SUPADEX AMM V1                                    │
├────────────────────────────────┬────────────────────────────────┬────────────────────────────────┤
│ Category                       │ Uniswap V4 Limitations         │ SupaDex Architectural Solution  │
├────────────────────────────────┼────────────────────────────────┼────────────────────────────────┤
│ 1. LVR & Toxic Flow            │ Passive LPs lose value to CEX- │ Native Volatility Decay Curve  │
│                                │ DEX arbitrageurs on stale tick │ + fast-decay dynamic spread to │
│                                │ prices before block inclusion. │ capture & internalize MEV.     │
├────────────────────────────────┼────────────────────────────────┼────────────────────────────────┤
│ 2. Hook Execution Overhead     │ Bitmask address checks and     │ Hybrid Hook/Plugin Dispatcher: │
│                                │ dynamic external calls add gas │ Zero-overhead native plugins   │
│                                │ and reentrancy vectors.        │ + isolated external hooks.     │
├────────────────────────────────┼────────────────────────────────┼────────────────────────────────┤
│ 3. Just-In-Time (JIT) Liquidity│ Bots frontrun swaps with tight │ Native Anti-JIT Fee Residency  │
│                                │ liquidity & backrun instantly, │ with epoch-based fee vesting   │
│                                │ stealing fees from passive LPs.│ for new liquidity additions.   │
├────────────────────────────────┼────────────────────────────────┼────────────────────────────────┤
│ 4. Single-Curve Monoculture    │ Tied strictly to concentrated  │ Multi-Curve Kernel Matrix:     │
│                                │ ticks ($xy=k$). Non-tick math  │ CLAMM + BinAMM (0-slippage) +  │
│                                │ requires convoluted hacks.     │ StableSwap under one Vault.    │
├────────────────────────────────┼────────────────────────────────┼────────────────────────────────┤
│ 5. Upgradeability & Governance │ Rigid, immutable singleton.    │ UUPS Modular Upgradeability    │
│                                │ Critical bug requires multi-   │ with timelocked governance &   │
│                                │ billion dollar migration.      │ emergency circuit breakers.    │
├────────────────────────────────┼────────────────────────────────┼────────────────────────────────┤
│ 6. Cross-Rollup EVM Portability│ Hard-coded EIP-1153 opcode     │ Dual-mode Transient Storage:   │
│                                │ crashes on non-Cancun L2s.     │ Assembly TSTORE/TLOAD with     │
│                                │                                │ automatic bitmap storage fallback.│
└────────────────────────────────┴────────────────────────────────┴────────────────────────────────┘
```

---

***REMOVED******REMOVED*** 3. High-Level System Architecture

```
                                      ┌───────────────────────────────────────┐
                                      │             USER / ROUTER             │
                                      │   (Universal Router / Permit2 / CoW)  │
                                      └───────────────────┬───────────────────┘
                                                          │
                                                          │ 1. unlock(data)
                                                          ▼
┌─────────────────────────────────────────────────────────────────────────────────────────────────────────────────┐
│                                          SUPADEX POOL MANAGER (UUPS)                                            │
│                                                                                                                 │
│   ┌─────────────────────────────────────────────────────────────────────────────────────────────────────────┐   │
│   │                                       TRANSIENT DELTA LEDGER                                            │   │
│   │   • EIP-1153 TSTORE/TLOAD (Cancun) with fallback bitmap ledger                                          │   │
│   │   • Tracks CurrencyDelta per account & currency across multi-hop calls                                  │   │
│   │   • Invariant: All deltas MUST be exactly 0 at completion of unlock                                     │   │
│   └─────────────────────────────────────────────────────────────────────────────────────────────────────────┘   │
│                                                          │                                                      │
│                    ┌─────────────────────────────────────┴────────────────────────────────────┐                  │
│                    │                                                                          │                  │
│                    ▼                                                                          ▼                  │
│   ┌──────────────────────────────────┐                                       ┌──────────────────────────────┐   │
│   │      NATIVE INTERNAL PLUGINS     │                                       │   ISOLATED EXTERNAL HOOKS    │   │
│   │   • Zero-call overhead (compiled)│                                       │   • Dynamic LP incentives    │   │
│   │   • Dynamic LVR Spread Engine    │                                       │   • TWAMM / Limit Orders     │   │
│   │   • Anti-JIT Liquidity Vesting   │                                       │   • KYC / Permissioned Pools │   │
│   │   • High-Precision Volatility TWAP│                                      │   • Custom Curve Modifiers   │   │
│   └──────────────────────────────────┘                                       └──────────────────────────────┘   │
│                    │                                                                          │                  │
│                    └─────────────────────────────────────┬────────────────────────────────────┘                  │
│                                                          │                                                      │
│                                                          ▼                                                      │
│   ┌─────────────────────────────────────────────────────────────────────────────────────────────────────────┐   │
│   │                                       MULTI-CURVE MATH ENGINES                                          │   │
│   │                                                                                                         │   │
│   │   ┌───────────────────────────┐   ┌────────────────────────────┐   ┌────────────────────────────────┐   │   │
│   │   │       CLAMM ENGINE        │   │       BIN-AMM ENGINE       │   │        STABLE-AMM ENGINE       │   │   │
│   │   │  Concentrated Liquidity   │   │  Discretized Liquidity     │   │     StableSwap Invariant       │   │   │
│   │   │   Tick Math (Q64.96)      │   │  Zero-Slippage Bins        │   │    Amplified Invariant (A)     │   │   │
│   │   └───────────────────────────┘   └────────────────────────────┘   └────────────────────────────────┘   │   │
│   └─────────────────────────────────────────────────────────────────────────────────────────────────────────┘   │
│                                                          │                                                      │
│                                                          ▼                                                      │
│   ┌─────────────────────────────────────────────────────────────────────────────────────────────────────────┐   │
│   │                                            SUPADEX VAULT                                                │   │
│   │   • ERC-6909 Native Claims Ledger (Internal Balance Mint/Burn)                                          │   │
│   │   • ERC-20 & Native ETH Physical Custody (Zero-loss settlement)                                         │   │
│   └─────────────────────────────────────────────────────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
```

---

***REMOVED******REMOVED*** 4. Core Subsystems

***REMOVED******REMOVED******REMOVED*** 4.1 Transient Delta Ledger & Flash Accounting
- In SupaDex, all swaps, liquidity modifications, and donations do not trigger immediate ERC-20 transfers.
- Instead, operations modify a transient balance delta: `BalanceDelta = (int128 amount0, int128 amount1)`.
- The caller must resolve all non-zero deltas before the end of the `unlock` callback via:
  1. `sync(Currency currency)` then transfer, then `settle(Currency currency)`: the vault credits exactly the tokens that arrived since `sync` (native ETH: `msg.value`).
  2. `take(Currency currency, address recipient, uint256 amount)`: Vault sends tokens to recipient.
  3. `mint(Currency currency, address recipient, uint256 amount)`: Vault mints ERC-6909 claim tokens.
  4. `burn(Currency currency, uint256 amount)`: Vault burns ERC-6909 claim tokens to offset delta.

***REMOVED******REMOVED******REMOVED*** 4.2 LVR-Mitigation & Volatility-Adaptive Pricing
- Loss-Versus-Rebalancing occurs when external reference prices change faster than on-chain pool prices, enabling latency arbitrageurs to extract value from passive LPs.
- SupaDex includes an integrated Dynamic Volatility Spread:
  $$\text{Fee}(t) = \text{BaseFee} + \gamma \cdot \sigma_{\text{inst}}(t) \cdot e^{-\lambda (t - t_{\text{last}})}$$
  where $\sigma_{\text{inst}}$ is instantaneous tick volatility and $\lambda$ is the fee decay half-life. Arbitrage bursts automatically spike fees, converting toxic MEV into LP revenue.

***REMOVED******REMOVED******REMOVED*** 4.3 Anti-JIT Liquidity Vesting Shield
- JIT attackers provide liquidity for single-block trades and extract fees with zero inventory risk.
- SupaDex tracks a deposit block per position (reset on every top-up) and linearly vests accrued swap fees, evaluated on every liquidity modification:
  - $\text{vestedBps} = \min(\lfloor \Delta_{\text{blocks}} \cdot 10\,000 / K \rfloor,\, 10\,000)$ where $K = \texttt{minResidencyBlocks}$.
  - Unvested fee share is confiscated via `feesHookDelta` (principal is never haircut) and credited to remaining in-range LPs through engine fee-growth `donate` (or `protocolFeesAccrued` if active liquidity is zero after exit).
  - Fee-collect pokes (`liquidityDelta = 0`) are subject to the same vesting schedule.

***REMOVED******REMOVED******REMOVED*** 4.4 Multi-Curve Kernel Matrix
1. **CLAMM (Concentrated Liquidity AMM)**:
   - Optimized Q64.96 square root price math with bitmap-searched initialized ticks.
2. **BinAMM (Discretized Bins)**:
   - Liquidity is deposited into discrete price bins with zero slippage inside each bin, enabling active liquidity management with minimal math overhead.
   - **Status:** the current engine is a multi-bin engine (ADR-0006, superseding ADR-0004); pool creation is enabled (`binAmmEnabled() == true`), but the BIN curve is paused at genesis on value-bearing chains until Jexi review and an external audit (see the status box above).
3. **StableAMM (Amplified Invariant Curve)**:
   - High capital efficiency for **near-1:1 pegged pairs only** (e.g. USDC/USDT, DAI/USDC). Pools always start at the
     normalised 1:1 peg (ADR-0007, deviation (c)), with per-pool A chosen by the creator within the governance range.
   - **Not supported:** yield-bearing, rebasing or rate-drifting assets (LSTs/LRTs such as wstETH/ETH, rETH, sDAI,
     stETH), pairs that are not near 1:1 after decimal normalisation, and rate-oracle pools. Canonical stable pools are
     created by the team at launch (see `docs/runbooks/GOVERNANCE.md`).

---

***REMOVED******REMOVED*** 5. Directory & Code Splitting Standards

```
contract/
├── core/                        ***REMOVED*** Singleton Vault, PoolManager, Upgradeable Proxy
├── periphery/                   ***REMOVED*** Routers, PositionManager, Multicall, Quoters
├── interfaces/                  ***REMOVED*** Pure interface definitions (IPoolManager, IVault, etc.)
├── errors/                      ***REMOVED*** Zero-string custom error declarations
├── events/                      ***REMOVED*** Decoupled event logging contracts
├── libraries/                   ***REMOVED*** Pure assembly math, transient storage, bitmaps
├── types/                       ***REMOVED*** User-defined value types (Currency, PoolKey, PoolId, BalanceDelta)
└── plugins/                     ***REMOVED*** Native plugins and external hook interfaces
```

---

***REMOVED******REMOVED*** 6. Security Invariants & Formal Verification Targets

1. **Delta Conservation Invariant**: At the end of every `unlock()` execution, all currency deltas in transient storage MUST equal zero.
2. **Vault Solvency Invariant**: For every token, $\text{Vault Balance} + \sum \text{Reserves} \ge \sum \text{ERC6909 Claims}$.
3. **Reentrancy Invariant**: `unlock()` cannot be recursively entered unless explicitly authorized by sub-context reentrancy guards.
4. **No-Free-Mint Invariant**: ERC-6909 claims can only be minted if backed 1:1 by positive transient deltas.
