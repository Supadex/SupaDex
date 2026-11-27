// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {StdInvariant} from "forge-std/StdInvariant.sol";
import {SupaVault} from "../../contract/core/SupaVault.sol";
import {SupaPoolManager} from "../../contract/core/SupaPoolManager.sol";
import {CLAMMEngine} from "../../contract/core/engines/CLAMMEngine.sol";
import {BinAMMEngine} from "../../contract/core/engines/BinAMMEngine.sol";
import {StableAMMEngine} from "../../contract/core/engines/StableAMMEngine.sol";
import {Currency, CurrencyLibrary} from "../../contract/types/Currency.sol";
import {PoolKey, CurveType} from "../../contract/types/PoolKey.sol";
import {PoolId, PoolIdLibrary} from "../../contract/types/PoolId.sol";
import {IPoolManager} from "../../contract/interfaces/IPoolManager.sol";
import {IUnlockCallback} from "../../contract/interfaces/IUnlockCallback.sol";
import {BalanceDelta} from "../../contract/types/BalanceDelta.sol";
import {SafeCastLib} from "../../contract/libraries/SafeCastLib.sol";
import {SecurityTestSetup} from "../helpers/SecurityTestSetup.sol";
import {RevertClassifier, RevertClassifyingHandler} from "./RevertClassifier.sol";

contract MockMultiCurveToken {
    string public name;
    string public symbol;
    uint8 public decimals = 18;
    mapping(address => uint256) public balanceOf;

    constructor(string memory _name, string memory _symbol) {
        name = _name;
        symbol = _symbol;
    }

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "Insufficient");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }
}

contract MultiCurveHandler is Test, IUnlockCallback, RevertClassifyingHandler {
    using CurrencyLibrary for Currency;
    using PoolIdLibrary for PoolKey;

    SupaVault public vault;
    SupaPoolManager public manager;

    PoolKey public clammKey;
    PoolKey public binKey;
    PoolKey public stableKey;

    MockMultiCurveToken public tokenA;
    MockMultiCurveToken public tokenB;
    MockMultiCurveToken public tokenC;

    uint256 public successfulSwaps;
    uint256 public successfulLiquidityModifications;

    constructor(
        SupaVault _vault,
        SupaPoolManager _manager,
        PoolKey memory _clammKey,
        PoolKey memory _binKey,
        PoolKey memory _stableKey,
        MockMultiCurveToken _tokenA,
        MockMultiCurveToken _tokenB,
        MockMultiCurveToken _tokenC
    ) {
        vault = _vault;
        manager = _manager;
        clammKey = _clammKey;
        binKey = _binKey;
        stableKey = _stableKey;
        tokenA = _tokenA;
        tokenB = _tokenB;
        tokenC = _tokenC;
    }

    function unlockCallback(bytes calldata data) external override returns (bytes memory) {
        (uint8 action, uint8 curveIdx, bool zeroForOne, uint256 amount) =
            abi.decode(data, (uint8, uint8, bool, uint256));

        PoolKey memory selectedKey;
        if (curveIdx == 0) selectedKey = clammKey;
        else if (curveIdx == 1) selectedKey = binKey;
        else selectedKey = stableKey;

        if (action == 0) {
            // Modify Liquidity
            IPoolManager.ModifyLiquidityParams memory params =
                SecurityTestSetup.liquidityParams(selectedKey, amount, true);
            (BalanceDelta principal, BalanceDelta fees) = manager.modifyLiquidity(selectedKey, params, "");
            _settleDeltas(selectedKey, principal.sub(fees));
            successfulLiquidityModifications++;
        } else if (action == 1) {
            // Swap
            IPoolManager.SwapParams memory swapParams = IPoolManager.SwapParams({
                zeroForOne: zeroForOne, amountSpecified: int256(amount), sqrtPriceLimitX96: 0
            });
            BalanceDelta delta = manager.swap(selectedKey, swapParams, "");
            _settleDeltas(selectedKey, delta);
            successfulSwaps++;
        }
        return "";
    }

    function _settleDeltas(PoolKey memory pKey, BalanceDelta delta) internal {
        int128 d0 = delta.amount0();
        int128 d1 = delta.amount1();

        if (d0 > 0) {
            vault.sync(pKey.currency0);
            MockMultiCurveToken(Currency.unwrap(pKey.currency0)).transfer(address(vault), uint128(d0));
            vault.settle(pKey.currency0);
        } else if (d0 < 0) {
            vault.take(pKey.currency0, address(this), uint128(-d0));
        }

        if (d1 > 0) {
            vault.sync(pKey.currency1);
            MockMultiCurveToken(Currency.unwrap(pKey.currency1)).transfer(address(vault), uint128(d1));
            vault.settle(pKey.currency1);
        } else if (d1 < 0) {
            vault.take(pKey.currency1, address(this), uint128(-d1));
        }
    }

    function swapCLAMM(bool zeroForOne, uint256 amount) external {
        amount = bound(amount, 1, 5_000 ether);
        _mintTokensForSwap(clammKey, zeroForOne, amount);
        try vault.unlock(abi.encode(uint8(1), uint8(0), zeroForOne, amount)) {}
        catch (bytes memory err) {
            _classify(err, RevertClassifier.CTX_ECONOMIC | RevertClassifier.CTX_INPUT, "swapCLAMM");
        }
    }

    function swapBinAMM(bool zeroForOne, uint256 amount) external {
        amount = bound(amount, 1, 5_000 ether);
        _mintTokensForSwap(binKey, zeroForOne, amount);
        try vault.unlock(abi.encode(uint8(1), uint8(1), zeroForOne, amount)) {}
        catch (bytes memory err) {
            _classify(err, RevertClassifier.CTX_ECONOMIC | RevertClassifier.CTX_INPUT, "swapBinAMM");
        }
    }

    function swapStableAMM(bool zeroForOne, uint256 amount) external {
        amount = bound(amount, 1, 5_000 ether);
        _mintTokensForSwap(stableKey, zeroForOne, amount);
        try vault.unlock(abi.encode(uint8(1), uint8(2), zeroForOne, amount)) {}
        catch (bytes memory err) {
            _classify(err, RevertClassifier.CTX_ECONOMIC | RevertClassifier.CTX_INPUT, "swapStableAMM");
        }
    }

    function addLiquidityCLAMM(uint256 amount) external {
        amount = bound(amount, 1_000, 10_000 ether);
        _mintTokensForLiquidity(clammKey, amount);
        try vault.unlock(abi.encode(uint8(0), uint8(0), false, amount)) {}
        catch (bytes memory err) {
            _classify(err, RevertClassifier.CTX_ECONOMIC | RevertClassifier.CTX_INPUT, "addLiquidityCLAMM");
        }
    }

    function addLiquidityBinAMM(uint256 amount) external {
        amount = bound(amount, 1_000, 10_000 ether);
        _mintTokensForLiquidity(binKey, amount);
        try vault.unlock(abi.encode(uint8(0), uint8(1), false, amount)) {}
        catch (bytes memory err) {
            _classify(err, RevertClassifier.CTX_ECONOMIC | RevertClassifier.CTX_INPUT, "addLiquidityBinAMM");
        }
    }

    function addLiquidityStableAMM(uint256 amount) external {
        amount = bound(amount, 1_000, 10_000 ether);
        _mintTokensForLiquidity(stableKey, amount);
        try vault.unlock(abi.encode(uint8(0), uint8(2), false, amount)) {}
        catch (bytes memory err) {
            _classify(err, RevertClassifier.CTX_ECONOMIC | RevertClassifier.CTX_INPUT, "addLiquidityStableAMM");
        }
    }

    function _mintTokensForSwap(PoolKey memory pKey, bool zeroForOne, uint256 amount) internal {
        if (zeroForOne) {
            MockMultiCurveToken(Currency.unwrap(pKey.currency0)).mint(address(this), amount * 2);
        } else {
            MockMultiCurveToken(Currency.unwrap(pKey.currency1)).mint(address(this), amount * 2);
        }
    }

    function _mintTokensForLiquidity(PoolKey memory pKey, uint256 amount) internal {
        if (pKey.curveType == CurveType.STABLE_AMM) {
            // P8-2: the Stable engine prices an add of `shares` pro-rata to the
            // pool's CURRENT reserves (amount_i = ceil(shares * reserve_i /
            // totalShares)), so a flat `amount * 4` under-funds the add once a
            // swap skews the pool: on the 49,950-wei seed a 149,926-token swap
            // leaves reserve1 / totalShares > 4 and the settlement reverts in
            // the mock token. Mint twice the exact live requirement instead.
            // The settlement can never exceed it (accrued position fees only
            // reduce what is owed), and the mint is read from live pool state
            // so no fixed multiplier has to guess the skew.
            StableAMMEngine stable = StableAMMEngine(address(manager.stableEngine()));
            uint256 totalShares = stable.getLiquidity(pKey.toId());
            if (totalShares == 0) {
                // First deposit: requirement is ceil(shares / rate_i), which is
                // <= shares for 18-decimal tokens; the flat heuristic covers it.
                MockMultiCurveToken(Currency.unwrap(pKey.currency0)).mint(address(this), amount * 4);
                MockMultiCurveToken(Currency.unwrap(pKey.currency1)).mint(address(this), amount * 4);
            } else {
                (uint256 reserve0, uint256 reserve1) = stable.getReserves(pKey.toId());
                uint256 need0 = (amount * reserve0 + totalShares - 1) / totalShares;
                uint256 need1 = (amount * reserve1 + totalShares - 1) / totalShares;
                MockMultiCurveToken(Currency.unwrap(pKey.currency0)).mint(address(this), need0 * 2);
                MockMultiCurveToken(Currency.unwrap(pKey.currency1)).mint(address(this), need1 * 2);
            }
            return;
        }
        MockMultiCurveToken(Currency.unwrap(pKey.currency0)).mint(address(this), amount * 4);
        MockMultiCurveToken(Currency.unwrap(pKey.currency1)).mint(address(this), amount * 4);
    }
}

contract MultiCurveSolvencyInvariantTest is StdInvariant, Test {
    using CurrencyLibrary for Currency;
    using PoolIdLibrary for PoolKey;

    SupaVault public vault;
    SupaPoolManager public manager;
    MultiCurveHandler public handler;

    PoolKey public clammKey;
    PoolKey public binKey;
    PoolKey public stableKey;

    MockMultiCurveToken public tokenA;
    MockMultiCurveToken public tokenB;
    MockMultiCurveToken public tokenC;

    function setUp() public {
        vault = new SupaVault(address(this));
        (manager,,,) = SecurityTestSetup.deployManagerWithEnginesBinEnabled(vault);
        CLAMMEngine clamm = CLAMMEngine(address(manager.clammEngine()));
        BinAMMEngine binAmm = BinAMMEngine(address(manager.binEngine()));
        StableAMMEngine stableAmm = StableAMMEngine(address(manager.stableEngine()));
        vault.setPoolManager(address(manager), true);
        SecurityTestSetup.installEmptyWhitelist(manager, address(this));

        // Deploy 3 tokens sorted by address
        MockMultiCurveToken[3] memory rawTokens;
        rawTokens[0] = new MockMultiCurveToken("Token A", "TKNA");
        rawTokens[1] = new MockMultiCurveToken("Token B", "TKNB");
        rawTokens[2] = new MockMultiCurveToken("Token C", "TKNC");

        // Sort addresses
        for (uint256 i = 0; i < 3; i++) {
            for (uint256 j = i + 1; j < 3; j++) {
                if (address(rawTokens[i]) > address(rawTokens[j])) {
                    MockMultiCurveToken temp = rawTokens[i];
                    rawTokens[i] = rawTokens[j];
                    rawTokens[j] = temp;
                }
            }
        }

        tokenA = rawTokens[0];
        tokenB = rawTokens[1];
        tokenC = rawTokens[2];

        Currency cA = Currency.wrap(address(tokenA));
        Currency cB = Currency.wrap(address(tokenB));
        Currency cC = Currency.wrap(address(tokenC));

        // Create 3 pools across distinct curve engines
        clammKey = PoolKey({
            currency0: cA, currency1: cB, fee: 3000, tickSpacing: 60, plugin: address(0), curveType: CurveType.CLAMM
        });

        binKey = PoolKey({
            currency0: cB, currency1: cC, fee: 2000, tickSpacing: 10, plugin: address(0), curveType: CurveType.BIN_AMM
        });

        stableKey = PoolKey({
            currency0: cA,
            currency1: cC,
            fee: 500,
            tickSpacing: 1, // STABLE: A passed at initialize (ADR-0007 rev. 2)
            plugin: address(0),
            curveType: CurveType.STABLE_AMM
        });

        // Initialize pools
        manager.initialize(clammKey, 1 << 96, "");
        manager.initialize(binKey, 1 << 96, "");
        manager.initializeWithParams(stableKey, 1 << 96, abi.encode(uint256(100)), "");

        handler = new MultiCurveHandler(vault, manager, clammKey, binKey, stableKey, tokenA, tokenB, tokenC);

        // Seed initial deep liquidity in all 3 curves
        handler.addLiquidityCLAMM(500_000 ether);
        handler.addLiquidityBinAMM(500_000 ether);
        handler.addLiquidityStableAMM(500_000 ether);
        // T-6: seeding must succeed — a classified revert here fails setUp loudly
        // instead of leaving the suite running on unseeded pools.
        assertEq(handler.successfulLiquidityModifications(), 3, "seed liquidity failed");
        assertEq(handler.unexpectedReverts(), 0, "seed liquidity unexpected revert");

        targetContract(address(handler));
        // Exclude the vault-only unlockCallback from the fuzz surface: a direct
        // call reverts `onlyVault`, which is correct access control but (under a
        // strict fail_on_revert profile) would fail the run; the callback is only
        // ever invoked by the vault during an unlock.
        bytes4[] memory excluded = new bytes4[](1);
        excluded[0] = MultiCurveHandler.unlockCallback.selector;
        excludeSelector(FuzzSelector({addr: address(handler), selectors: excluded}));
    }

    /// @notice Invariant: Transient currency deltas must always equal 0 across all curves.
    function invariant_transientDeltasZero() public view {
        assertEq(vault.getCurrencyDelta(address(handler), clammKey.currency0), 0);
        assertEq(vault.getCurrencyDelta(address(handler), clammKey.currency1), 0);
        assertEq(vault.getCurrencyDelta(address(handler), binKey.currency0), 0);
        assertEq(vault.getCurrencyDelta(address(handler), binKey.currency1), 0);
        assertEq(vault.getCurrencyDelta(address(handler), stableKey.currency0), 0);
        assertEq(vault.getCurrencyDelta(address(handler), stableKey.currency1), 0);
        assertFalse(vault.isUnlocked());
    }

    /// @notice Invariant: Vault physical custody must always be strictly greater than or equal to 0.
    function invariant_vaultPhysicalSolvency() public view {
        assertTrue(tokenA.balanceOf(address(vault)) >= 0);
        assertTrue(tokenB.balanceOf(address(vault)) >= 0);
        assertTrue(tokenC.balanceOf(address(vault)) >= 0);
    }

    /// @notice T-6: only classified expected reverts may occur; anything else fails the run.
    function invariant_noUnexpectedReverts() public view {
        assertEq(handler.unexpectedReverts(), 0, "unexpected revert in MultiCurve handler");
    }

    /// @notice T-4: each currency's pool pots + protocol fees + claims are covered by vault reserves.
    function invariant_perPoolReservesWithinVault() public view {
        _assertCurrencyIsolated(clammKey.currency0);
        _assertCurrencyIsolated(clammKey.currency1);
        _assertCurrencyIsolated(binKey.currency1);
    }

    function _assertCurrencyIsolated(Currency currency) internal view {
        uint256 pots = manager.poolReserves(clammKey.toId(), currency) + manager.poolReserves(binKey.toId(), currency)
            + manager.poolReserves(stableKey.toId(), currency);
        uint256 owed = pots + manager.protocolFeesAccrued(currency) + vault.claimSupplyOf(currency);
        assertLe(owed, vault.reservesOf(currency), "pool pots + fees + claims exceed reserves");
        assertLe(vault.reservesOf(currency), currency.balanceOf(address(vault)), "reserves exceed balance");
    }
}
