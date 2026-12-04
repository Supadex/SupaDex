// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {PoolId} from "../types/PoolId.sol";
import {Currency} from "../types/Currency.sol";

/**
 * @title PoolErrors
 * @notice Library containing custom errors for pool state, liquidity, ticks, and swap execution.
 */
library PoolErrors {
    /**
     * @dev Thrown when attempting to initialize an already initialized pool.
     */
    error PoolAlreadyInitialized(PoolId id);

    /**
     * @dev Thrown when attempting an operation on an uninitialized pool.
     */
    error PoolNotInitialized(PoolId id);

    /**
     * @dev Thrown when currencies in PoolKey are not strictly ordered (currency0 >= currency1).
     */
    error CurrenciesOutOfOrderOrEqual();

    /**
     * @dev Thrown when the tick spacing is zero or negative or exceeds bounds.
     */
    error InvalidTickSpacing(int24 tickSpacing);

    /**
     * @dev Thrown when ticks are not divisible by tick spacing.
     */
    error TickNotSpaced(int24 tick, int24 tickSpacing);

    /**
     * @dev Thrown when lower tick is greater than or equal to upper tick.
     */
    error TicksMisordered(int24 tickLower, int24 tickUpper);

    /**
     * @dev Thrown when a tick is outside the valid mathematical bounds [-887272, 887272].
     */
    error TickOutOfBounds(int24 tick);

    /**
     * @dev Thrown when price limit specified in a swap is out of valid bounds.
     */
    error PriceLimitOutOfBounds(uint160 sqrtPriceLimitX96);

    /**
     * @dev Thrown when price limit in swap has already been reached.
     */
    error PriceLimitAlreadyExceeded(uint160 currentPrice, uint160 sqrtPriceLimitX96);

    /**
     * @dev Thrown when liquidity added/removed causes arithmetic overflow.
     */
    error LiquidityOverflow();

    /**
     * @dev Thrown when swap specified zero amount.
     */
    error ZeroSwapAmount();

    /**
     * @dev Thrown when swap output is less than minimum specified or input exceeds maximum.
     */
    error SlippageExceeded();

    /**
     * @dev Thrown when protocol fee exceeds the maximum take rate.
     */
    error InvalidProtocolFee(uint24 protocolFee);

    /**
     * @dev Thrown when the caller is not the protocol fee controller.
     */
    error InvalidProtocolFeeController();

    /**
     * @dev Thrown when a pool plugin is not on the whitelist.
     */
    error PluginNotWhitelisted(address plugin);

    /**
     * @dev Thrown when plugin whitelist is unset at initialize.
     */
    error PluginWhitelistRequired();

    /**
     * @dev Thrown when a non-manager calls a curve engine entrypoint.
     */
    error NotPoolManager();

    /**
     * @dev Legacy; engines bind `poolManager` immutably in constructors.
     */
    error PoolManagerAlreadySet();

    /**
     * @dev Thrown when a swap cannot fill the requested amount.
     */
    error InsufficientLiquidity();

    /**
     * @dev Thrown when a fee exceeds 1_000_000 pips.
     */
    error InvalidFee(uint24 fee);

    /**
     * @dev Thrown when a plugin returns a delta without permission.
     */
    error HookDeltaNotAllowed(address plugin);

    /**
     * @dev Thrown when a hook delta exceeds the per-operation cap.
     */
    error HookDeltaCapExceeded();

    /**
     * @notice I-01 redesign (2026-11-27): a non-zero afterSwap haircut on a pool
     * with no hook-delta configuration (`maxHaircutBps == 0`). The feature is
     * off by default and must be enabled per pool by governance.
     */
    error HookDeltaNotEnabled(PoolId id);

    /**
     * @notice I-01 redesign (2026-11-27): a `HookDeltaConfig` fails set-time
     * validation (hard cap exceeded, splits not exhaustive, or a
     * beneficiary/share mismatch).
     */
    error InvalidHookDeltaConfig();

    /**
     * @dev Thrown when donate is attempted with no active liquidity to credit.
     */
    error NoLiquidityToDonate();

    /**
     * @notice Thrown when a StableSwap Newton iteration fails to converge.
     */
    error StableMathNotConverged();

    /**
     * @notice Thrown when a StableSwap pool is created for tokens with different (or unknown) decimals.
     */
    error StableDecimalsMismatch(uint8 decimals0, uint8 decimals1);

    /**
     * @notice Thrown when the first deposit does not exceed the locked minimum liquidity.
     */
    error InsufficientInitialLiquidity(uint256 liquidity, uint256 minimum);

    /**
     * @notice Thrown when pool creation is attempted for a curve type that is disabled.
     */
    error CurveDisabled(uint8 curveType);

    // ---------------------------------------------------------------- remediation-2 (2026-10-21)

    /**
     * @notice CLAMM: cumulative gross liquidity referencing one tick exceeds `maxLiquidityPerTick` (Issue 4).
     */
    error TickLiquidityOverflow(int24 tick, uint256 liquidityGross, uint256 maxLiquidityPerTick);

    /**
     * @notice BIN: bin step (carried in PoolKey.tickSpacing) is outside [MIN_BIN_STEP, MAX_BIN_STEP].
     */
    error InvalidBinStep(int24 binStep);

    /**
     * @notice BIN: a bin id's price falls outside the supported TickMath price range.
     */
    error BinIdOutOfBounds(int24 binId);

    /**
     * @notice BIN: a position spans more bins than MAX_BINS_PER_POSITION (bounded iteration).
     */
    error BinRangeTooWide(int24 binLower, int24 binUpper, uint256 maxBins);

    /**
     * @notice STABLE: token decimals above 18 (cannot be normalised by an integer multiplier).
     */
    error StableDecimalsUnsupported(uint8 decimals0, uint8 decimals1);

    /**
     * @notice STABLE: amplification outside [MIN_A, MAX_A] (PoolKey.tickSpacing carries the initial A).
     */
    error StableInvalidAmplification(uint256 a);

    /**
     * @notice STABLE: ramp parameters violate MIN_RAMP_TIME / MAX_A_CHANGE, or a ramp is already active.
     */
    error StableInvalidRamp(uint256 futureA, uint256 futureTime);

    /**
     * @notice STABLE: the swap would leave normalised reserves outside the supported imbalance range.
     */
    error StableImbalanceExceeded(uint256 reserveHigh, uint256 reserveLow, uint256 maxRatio);

    /**
     * @notice STABLE: post-swap invariant check failed (D decreased).
     */
    error StableInvariantViolated(uint256 dBefore, uint256 dAfter);

    /**
     * @notice STABLE: stopRampA called while no amplification ramp is active (Edith 7-B).
     */
    error StableNoActiveRamp(uint256 futureATime);

    /**
     * @notice Curve-specific pool creation parameters are malformed (CLAMM/BIN: must be empty; STABLE: abi.encode(A)).
     */
    error InvalidInitParams();

    /**
     * @notice STABLE: governance amplification range invalid (must satisfy MIN_A <= minA <= maxA <= MAX_A).
     */
    error StableInvalidARange(uint256 minA, uint256 maxA);

    /**
     * @notice Caller is not the governance owner of the PoolManager (timelock).
     */
    error NotGovernance();

    /**
     * @notice Thrown when a pool would pay out more of `currency` than it has recorded (M-01).
     */
    error PoolInsolvent(PoolId id, Currency currency, uint256 requested, uint256 available);
}
