***REMOVED*** Runbook: configuring an LVR oracle feed (ADR-0009)

Status: draft for review (Edith / Jexi). PRODUCTION READINESS NOT ESTABLISHED.

***REMOVED******REMOVED*** What is acceptable
- **Only official Chainlink proxies, on the same chain, for the direct pair.** The feed must price base/quote itself. No composite or derived feeds (for example ETH/USD × USD/USDC), no feeds bridged from another chain, no third-party "Chainlink-compatible" feeds, and never the test-only `MockChainlinkAggregator` (it refuses to deploy outside anvil 31337).
- One plugin per pool. An LVR pool cannot also use AntiJIT. If both are needed, the answer is a purpose-built combined plugin, reviewed as one unit (ADR-0009 9-D).

***REMOVED******REMOVED*** Registry (config/oracle-feeds.json)
For each feed, one reviewer copies these fields from the Chainlink feed page (data.chain.link / docs.chain.link): proxy address, exact `description()`, decimals, heartbeat, deviation threshold, the pool tokens (base/quote), and on L2s the official sequencer-uptime feed. A second reviewer re-checks every field and records the source URL. **No production entries exist yet.**

***REMOVED******REMOVED*** Procedure (every `setOracleConfig` / `setSequencerUptimeFeed`)
1. **Fail closed (ADR-0009, remediation-4):** on every chain except the explicit exemption allowlist in `ChainIds.isSequencerExempt` (Ethereum 1, Sepolia 11155111, Holesky 17000, Hoodi 560048, BNB 56/97, Avalanche 43114, Gnosis 100, Fantom 250, Polygon PoS 137 / Amoy 80002, anvil 31337), the sequencer-uptime feed must be set first. This includes every rollup (Base, OP, Arbitrum, Linea, Scroll, zkSync, Polygon zkEVM 1101, Mantle 5000, Blast 81457), Monad and any unknown chain id. If no official Chainlink uptime feed exists on that chain, LVR external feeds cannot be configured there (pools keep endogenous pricing). `requiresSequencerFeed(chainId)` on the plugin exposes the rule. Grace must be ≥ 3,600 s, and 3,600 s is recommended. The plugin enforces this: `setOracleConfig` reverts `InvalidOracleConfig(9)` without one.
   - **Why the validator-set chains are exempt (Edith, ADR-0009):** BNB, Avalanche, Gnosis, Fantom and Polygon PoS have no single sequencer. Polygon PoS checkpointing to Ethereum affects finality, not swap liveness, and Chainlink publishes no uptime feed for it.
   - **Exemption does not approve any feed.** Every price feed on an exempt chain must still be a verified official same-chain Chainlink direct-pair proxy (rules above, two reviewers). **Fantom 250:** nothing is configured unless the feed is verified at deploy time (Fantom is being superseded by Sonic; feed availability may change).
2. Choose the parameters:
   - heartbeat = published heartbeat. It may be at most +10%. Tighter than published means constant fallback.
   - deadbandBps ≥ the published deviation threshold.
   - maxDeviationBps > deadband. Use 500–1,000 for majors.
   - fallbackFeePips ≥ the pool's static fee.
   - invert so that the feed prices currency0 in currency1.
3. Dry run on a fork of the target chain. Schedule and execute the timelock call there, then run:
   `ORACLE_ENTRY=<name> POOL_CURRENCY0=… POOL_CURRENCY1=… POOL_FEE=… POOL_TICK_SPACING=… LVR_PLUGIN=… forge script script/OracleConfigCheck.s.sol --fork-url <rpc>`
   Every check must pass (0 failures). This includes `previewOracle` status 0 and a deviation within maxDeviation, which proves that invert and decimals produce the expected price.
4. Schedule the call on the timelock (48 h minimum delay on value-bearing chains). Publish the calldata, the registry entry and the dry-run output so the canceller and the community can review them during the delay.
5. After execution, run OracleConfigCheck again against the live chain (read-only).

***REMOVED******REMOVED*** Frontend feed allowlist (APUS-SDX070-006): the admin page only
The SupaDex admin page (Supadex_Admin-page) has a committed allowlist of official Chainlink feeds per chain. It is
in **`src/config/chainlinkFeeds.ts`** in the Admin-page repo (`CHAINLINK_FEED_ALLOWLIST`, `allowedFeed()`).

**Entries.** Each entry records:
- the proxy address;
- the pair or `description()`;
- decimals;
- heartbeat;
- kind (PRICE / SEQUENCER_UPTIME);
- the source URL and the date it was read.

**Current lists:**
- **31337:** the seeded local mocks only.
- **11155111 (Sepolia):** 7 price feeds, copied from docs.chain.link on 2026-11-01.
- **84532 (Base Sepolia):** deliberately empty. Base is an L2, so the overlay requires a sequencer-uptime feed
  there, and none exists on Base Sepolia (docs.chain.link lists one only for Base mainnet). Every feed is refused.
- **Any other chain:** no list, so every feed is refused.

**Enforced only when the op is scheduled or executed from the admin page.** The admin console's timelock chokepoint
(`consoleRefusal`: schedule and execute) refuses a `setOracleConfig` / `setSequencerUptimeFeed` whose feed is not on
that chain's list. The console's oracle form checks it before preflight, and so does the RUNBOOK ONLY badge in the
queue monitor. **The contracts do not enforce it.** An op that is scheduled **and** executed through a Safe, `cast`,
a script or any other client is **not** stopped by this allowlist. The most the admin page can do for such an op is
flag it while it is queued and refuse to execute it from the console.

**Manual feed check (required for every Safe / cast / scripted op).** Before signing the schedule, and again before
signing the execute, a reviewer checks the feed against docs.chain.link
(<https://docs.chain.link/data-feeds/price-feeds/addresses>, the right network and the "Show more details" view;
for uptime feeds, <https://docs.chain.link/data-feeds/l2-sequencer-feeds>). Compare these fields:
1. **Address.** Decode **both levels** of the calldata. `cast calldata-decode` needs the function signature, so:
   - **Level 1:** decode the timelock `schedule(...)` (or `execute(...)`) call with the timelock's signature and read
     its target and `data` argument;
   - **Level 2:** decode that inner `data` as `setOracleConfig(...)` / `setSequencerUptimeFeed(...)` with that
     function's signature (`cast 4byte-decode` can help identify it, but confirm the selector matches).

   The `feed` argument from the level-2 decode must be exactly the proxy address listed for the **same chain** as
   the target. Compare the full address; do not stop at the first and last few characters. Decoding only the outer
   call does not show the feed.
2. **Description.** `cast call <feed> "description()(string)" --rpc-url <rpc>` must equal the pair on the page
   exactly. This is the direct pair for the pool, not a composite.
3. **Decimals.** `cast call <feed> "decimals()(uint8)" --rpc-url <rpc>` must equal the decimals on the page.

Then do the following:
- **Cross-check the admin-page allowlist.** The feed must also be on the list in `src/config/chainlinkFeeds.ts`, with
  the same address, description and decimals. If it is not, stop. Add it to the allowlist first through a reviewed
  Admin-page PR, citing the docs.chain.link source and the date read, then come back to this check.
- **Second reviewer.** A second reviewer repeats all three checks.
- **Record.** Write down both reviewers, the URL and the read time (WAT) in the published review notes for the op.
- **Not exempt.** The steps in "Procedure" above (sequencer feed first, parameters, OracleConfigCheck dry run,
  publishing during the delay) still apply; this check does not replace them.

**Keeping the list current.** Chainlink can rotate or retire feeds. Any change to this runbook's registry
(`config/oracle-feeds.json`), or to a feed used in production, needs a matching update of
`src/config/chainlinkFeeds.ts` in Admin-page, reviewed by Jexi.

***REMOVED******REMOVED*** Known limits (do not over-claim)

***REMOVED******REMOVED*** LVR-protection claims require the oracle overlay (I-07)

The endogenous fee alone is **not** "LVR protection" in the sense of protection
against external (CEX) prices, and must never be marketed as such:

- `LVRShieldPlugin.beforeSwap` (`contract/plugins/native/LVRShieldPlugin.sol:186-227`)
  computes the fee from **pre-trade** observations: realised tick movement over
  the trailing 12 s window (`VolatilityTWAPOracle.getInstantaneousVolatility`,
  `VolatilityTWAPOracle.sol:198-216`, comparing `latestTicks` with the tick 12 s
  earlier). The trade that moves the price pays the decayed **prior** fee; only
  later swaps pay the surcharge. The pool's own ticks can also be pushed to
  raise other users' fees (griefing at the attacker's own cost).
- Meaningful protection against toxic flow priced off an external market comes
  only from the oracle overlay: `_applyOracle` (`LVRShieldPlugin.sol:239+`),
  which surcharges swaps when the pool price deviates from the configured
  Chainlink feed (`setOracleConfig`, ADR-0009; procedure above).
- **Rule:** a pool may be described as having "LVR protection" only while a
  feed is configured for it (`getOracleConfig(poolId).feed != address(0)`).
  A pool with no feed configured offers only the endogenous adaptive fee; the
  permitted wording for it is the claims-register wording — "adaptive-fee plugin
  … surcharges swaps after realised pool-tick movement (endogenous signal,
  capped at 10%)" — and the prohibited wording ("Eliminates LVR", "Guarantees
  arbitrage prevention", "CEX fair-price LVR measurement", …) applies in full.
  See `docs/audit/CLAIMS_REGISTER.md`, "Dynamic LVR Protection" row.
- **Frontend follow-up:** the supaswap / Admin-page UIs must show the
  per-pool oracle status (feed configured or not) wherever "LVR protection"
  is displayed, and must not show an "LVR protected" badge for a pool with no
  feed configured.

- **Feed lag:** within the heartbeat and below the deviation threshold, the feed can legitimately lag the market. The overlay then charges only on the measured deviation (test `test_feedLag_withinHeartbeat_underCharges`: true price 1.03, feed and pool at 1.00, only the 3,000-pip base fee is charged). The overlay is a surcharge heuristic, not manipulation-resistant pricing.
- When the feed or sequencer is unusable, swaps never revert. They pay max(endogenous fee, fallbackFee) and the fallback reason is emitted.
- Deviation above maxDeviation (reason 6, feed healthy), APUS-SUPADEX-023: a trade in the arbitrage direction pays max(endogenous, fallbackFee, base + surcharge capped at maxDeviation). Pushing past maxDeviation and returning therefore never costs less than a direct arbitrage. Choose alpha, deadband and maxDeviation knowing that base + alpha·(maxDeviation − deadband)·100/10,000 pips (capped at 100,000) is the fee arbitrageurs pay at and beyond maxDeviation.

***REMOVED******REMOVED*** Sequencer-uptime feed availability (SDX-056, checked 2026-10-21 ~20:05 WAT)
Sources: Chainlink "L2 Sequencer Uptime Feeds" page <https://docs.chain.link/data-feeds/l2-sequencer-feeds> (page source: <https://github.com/smartcontractkit/documentation/blob/main/src/content/data-feeds/l2-sequencer-feeds.mdx>), the Data Feeds address pages <https://docs.chain.link/data-feeds/price-feeds/addresses?network=…>, and the reference-data-directory JSON the address pages are built from (URLs from the docs' `src/features/data/chains.ts`). The page says: *"Chainlink is no longer expanding L2 Sequencer Uptime Feeds to additional networks."* Supported networks listed: Arbitrum, Base, Celo, Mantle, MegaETH, Metis, OP, Scroll, Soneium, X Layer, zkSync (mainnets only).

| Chain | Official uptime feed | Evidence |
|---|---|---|
| Mantle 5000 | **Exists.** Proxy `0xaDE1b9AbB98c6A542E4B49db2588a3Ec4bF7Cdf0` (aggregator `0x154650BD0B40E449214f9c544cE693889ae65f27`) | Listed on the L2 sequencer page ("Mantle Mainnet"); RDD entry "L2 Sequencer Uptime Status Feed" in <https://reference-data-directory.vercel.app/feeds-ethereum-mainnet-mantle-1.json> (address page `?network=mantle`). Read-only check via `https://rpc.mantle.xyz` (chain id 5000): `description()` = "L2 Sequencer Uptime Status Feed", `aggregator()` = 0x1546…5f27, `latestRoundData` answer 0 (up), startedAt 1772608187 (2026-03-04 08:09 WAT), updatedAt 1792571584 (2026-10-21 09:33 WAT). Still needs the 2-reviewer registry process before use. |
| Polygon zkEVM 1101 | **None.** | Not on the L2 sequencer page. The Polygon zkEVM feeds directory <https://reference-data-directory.vercel.app/feeds-ethereum-mainnet-polygon-zkevm-1.json> (address page `?network=polygon-zkevm`) has 11 feeds (LINK/USD, BTC/USD, POL/USD, USDT/USD, wstETH-stETH, LINK/ETH, DAI/USD, rETH/ETH, ETH/USD, USDC/USD, AAVE/USD) and no uptime feed. ⇒ LVR external feeds cannot be configured on 1101 (endogenous only). |
| Blast 81457 | **None.** | Not on the L2 sequencer page, and Blast is not a Chainlink Data Feeds network in the docs at all (absent from `chains.ts`; no address page). ⇒ LVR external feeds cannot be configured on 81457. |
| (also) Linea 59144 | **None.** | Not on the L2 sequencer page; no uptime entry in <https://reference-data-directory.vercel.app/feeds-ethereum-mainnet-linea-1.json>. ⇒ no LVR external feeds on Linea. |
| (also) testnets (Base/OP/Arbitrum Sepolia) | Not listed on the page (mainnets only) | Testnet LVR feeds would need an uptime feed that the docs do not list; use local anvil mocks for testing. |

No production registry entries were added. Re-check this table before any value-bearing deploy (the page can change).

