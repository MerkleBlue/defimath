# DeFiMath [![License: MIT][license-badge]][license]

[license]: https://opensource.org/licenses/MIT
[license-badge]: https://img.shields.io/badge/License-MIT-blue.svg

![Tests](https://github.com/MerkleBlue/defimath/actions/workflows/test.yml/badge.svg)
[![npm version](https://img.shields.io/npm/v/defimath-lib.svg)](https://www.npmjs.com/package/defimath-lib)
[![npm downloads](https://img.shields.io/npm/dm/defimath-lib.svg)](https://www.npmjs.com/package/defimath-lib)
[![Solidity](https://img.shields.io/badge/Solidity-%3E%3D0.8.31%20%7C%7C%200.9.x-blue.svg)](https://soliditylang.org)

> Gas-optimized Solidity library for DeFi math. Black-Scholes option pricing at **2,582 gas**, with a broad set of primitives across math, interest rates, statistics, and derivatives.

[DeFiMath](https://defimath.com) is a pure-Solidity library of DeFi math primitives. 50+ functions across four modules: low-level math, derivatives, interest rates, and statistics. No external runtime dependencies. MIT-licensed.

## Why DeFiMath

- **Unlocks new use cases.** Gas-efficient enough to make real-time options pricing, on-chain IV solving on every quote, and risk-adjusted vault fees economically viable. Use cases that were previously off-chain workarounds now fit in a single transaction.
- **Breadth.** 50+ primitives spanning math (`exp`, `ln`, `sqrt`), derivatives (Black-Scholes & Black-76 + Greeks, binary options, IV solver), interest rates (compound, present value, IRR, YTM), and statistics (volatility, Sharpe, VaR, CVaR, max drawdown).
- **Pure Solidity.** ~16KB published, zero runtime dependencies, easy to audit.
- **Validated precision.** Sub-5e-12 relative error on options pricing. Every math primitive carries an explicit, enforced error bound — from 2e-18 (`sqrt`) to 1e-12 (`pow`) — measured as relative error where the result is ≥ 1 and absolute error near a root or for bounded functions like `stdNormCDF` and `erf`; see the per-function tables below. Validated against `simple-statistics`, `black-scholes`, `greeks`, and `math-erf` reference libraries.

## Benchmarks

Every function is benchmarked against existing on-chain implementations. A representative comparison:

| Function | DeFiMath | Next best | Multiple |
| :------- | -------: | --------: | -------: |
| `call` | **2,582** | 13,360 (Derivexyz) | **5.2×** |
| `put`  | **2,592** | 13,363 (Derivexyz) | **5.2×** |
| `call` | **1,913** | 16,212 (Haptic)    | **8.5×** |
| `delta`           | **1,661** | 8,621 (Derivexyz)  | **5.2×** |
| `vega`            | **1,373** | 7,490 (Derivexyz)  | **5.5×** |
| `ln`              | **390**   | 518 (Solady)       | 1.3× |
| `sqrt`            | **197**   | 384 (Solady)       | **1.9×** |
| `cbrt`            | **340**   | 550 (Solady)       | **1.6×** |
| `stdNormCDF`      | **618**   | 3,115 (SolStat)    | **5.0×** |
| `stdNormPDF`      | **320**   | 761 (SolStat)      | **2.4×** |

Full per-function tables in the [defimath-compare README](https://github.com/MerkleBlue/defimath-compare#readme).

## Install

### Hardhat / npm

```bash
npm install defimath-lib
```

### Foundry

```bash
forge install defimath-lib=MerkleBlue/defimath
```

Then add to `remappings.txt`:

```
defimath-lib/=lib/defimath-lib/
```

The `defimath-lib=` install alias plus this remapping make the same `import "defimath-lib/contracts/derivatives/BlackScholes.sol"` line work under both Foundry and Hardhat. Without the remapping, Foundry auto-detects `contracts/` as the src directory and produces `defimath-lib/=lib/defimath-lib/contracts/`, which collides with the leading `contracts/` segment in the import path.

Either way, your project must target **Solidity `>=0.8.31 <0.10.0`** — any 0.8.31+ or 0.9.x compiler — and **`evmVersion: "osaka"`** (Fusaka). The library uses the `clz` Yul builtin (added in Solidity 0.8.31) which emits the `CLZ` opcode introduced in Osaka — both the compiler version and EVM target are hard requirements.

## Usage

```solidity
// SPDX-License-Identifier: MIT
pragma solidity >=0.8.31 <0.10.0;

import "defimath-lib/contracts/derivatives/BlackScholes.sol";

contract OptionsExchange {
    function quote(
        uint128 spot, uint128 strike, uint32 timeToExp,
        uint64 vol, uint64 rate
    ) external pure returns (uint256 callPx, uint256 putPx) {
        callPx = BlackScholes.call(spot, strike, timeToExp, vol, rate);
        putPx  = BlackScholes.put(spot, strike, timeToExp, vol, rate);
    }
}
```

All values use 18-decimal fixed-point (`1e18 = 1.0`). Time is in seconds. See module docs for full parameter conventions.

## Functions

### Math primitives — `Math` (Math.sol)

| Function | Gas | Max abs error | Max rel error | Description |
| :------- | --: | ------------: | ------------: | :---------- |
| `exp`        | 289  | 3.0e-16 | 2.2e-14 | Exponential function `e^x` |
| `ln`         | 390  | 1.0e-15 | 1.6e-15 | Natural logarithm |
| `log2`       | 406  | 1.0e-15 | 1.6e-15 | Base-2 logarithm |
| `log10`      | 406  | 1.0e-15 | 1.6e-15 | Base-10 logarithm |
| `pow`        | 761  | 1.0e-14 | 1.0e-12 | Power function `x^a` |
| `sqrt`       | 197  | 1.0e-18 | 2.0e-18 | Square root |
| `cbrt`       | 340  | 1.0e-16 | 2.0e-13 | Cube root |
| `expm1`      | 295  | 8.0e-16 | 2.2e-14 | `e^x − 1` (precision-preserving for small x) |
| `log1p`      | 494  | 1.0e-15 | 3.0e-15 | `ln(1 + x)` (precision-preserving for small x) |
| `stdNormCDF` | 618  | 3.0e-15 |       — | Standard normal CDF Φ(x) |
| `stdNormPDF` | 320  | 3.0e-16 |       — | Standard normal PDF φ(x) |
| `erf`        | 649  | 2.0e-15 |       — | Error function |
| `mulDiv`     | 155  |   exact |   exact | `(a · b) / d` with full 512-bit intermediate precision |
| `mul`        | 130  |   exact |   exact | `(a · b) / 1e18` — fixed-point multiply with denominator baked in |
| `abs`        | 17   |   exact |   exact | Branchless `\|int256\|` (handles `int256.min` cleanly) |
| `min`        | 23   |   exact |   exact | Branchless minimum of two `uint256` |
| `max`        | 23   |   exact |   exact | Branchless maximum of two `uint256` |
| `clamp`      | 78   |   exact |   exact | Clamp `x` into `[lo, hi]` (composed `max` then `min`) |
| `avg`        | 21   |   exact |   exact | Overflow-safe `(a + b) / 2` via `(a & b) + ((a ^ b) >> 1)` |

*Figures are the error bounds the test suite enforces — the constants in [`constants/Constants.mjs`](constants/Constants.mjs), asserted against a JS / decimal.js reference across each function's full documented domain. The metric follows the **result** magnitude: **relative** where `|result| ≥ 1`, **absolute** where `|result| < 1`. Relative error is undefined at a function's root (`ln` at `x = 1`, `expm1`/`log1p` at `x = 0`), where any nonzero error divides by ~0 — absolute is the meaningful bound there. Both are published wherever the suite bounds both. `—` marks a metric the suite does not bound: `erf`, `stdNormCDF` and `stdNormPDF` are bounded in [−1, 1], [0, 1] and [0, 1/√(2π)] so only absolute is meaningful. `sqrt`'s absolute bound of `1.0e-18` is exactly 1 wei — it is correctly rounded below 1. `log2`, `log10` and `log1p` inherit `ln`'s bounds. `exact` denotes integer-arithmetic functions with no approximation error.*

### Derivatives — `BlackScholes`, `Black76`, `BinaryOptions`, `Futures`

**Black-Scholes** (`BlackScholes.sol`) — European options, spot / lognormal:

| Function | Gas | Max abs error | Max rel error | Description |
| :------- | --: | ------------: | ------------: | :---------- |
| `call`              | 2,582           | 1.3e-10 |   5e-12 | European call price |
| `put`               | 2,592           | 1.3e-10 |   5e-12 | European put price |
| `delta`             | 1,661           | 1.2e-13 |       — | First derivative w.r.t. spot (|δ| ≤ 1) |
| `gamma`             | 1,433           | 3.2e-15 |   5e-12 | Second derivative w.r.t. spot |
| `theta`             | 3,101           | 1.9e-12 |   5e-12 | Time decay (per day) |
| `vega`              | 1,373           |   4e-13 |   5e-12 | Sensitivity to volatility |
| `impliedVolatility` | 11,564 / 11,625 |    2e-6 |  1.0e-6 | IV via Newton-Raphson (call / put) |

**Black-76** (`Black76.sol`) — European options on a future:

| Function | Gas | Max abs error | Max rel error | Description |
| :------- | --: | ------------: | ------------: | :---------- |
| `call`              | 2,552           | 1.3e-10 |   5e-12 | European call on a future |
| `put`               | 2,565           | 1.3e-10 |   5e-12 | European put on a future |
| `delta`             | 1,915           | 1.2e-13 |       — | First derivative w.r.t. future (|δ| ≤ 1) |
| `gamma`             | 1,704           | 3.2e-15 |   5e-12 | Second derivative w.r.t. future |
| `theta`             | 3,255           | 1.9e-12 |   5e-12 | Time decay (per day) |
| `vega`              | 1,659           |   4e-13 |   5e-12 | Sensitivity to volatility |
| `impliedVolatility` | 11,663 / 11,705 |    2e-6 |  1.0e-6 | IV via Newton-Raphson (call / put) |

**Binary options** (`BinaryOptions.sol`) — cash-or-nothing, unit payout:

| Function | Gas | Max abs error | Max rel error | Description |
| :------- | --: | ------------: | ------------: | :---------- |
| `call`  | 1,913 | 2e-12 | — | Cash-or-nothing call |
| `put`   | 1,918 | 2e-12 | — | Cash-or-nothing put |
| `delta` | 1,717 | 1e-13 | — | Binary delta (signed) |
| `gamma` | 1,859 | 1e-15 | — | Binary gamma (signed) |
| `theta` | 3,161 | 1e-14 | — | Binary theta (per day) |
| `vega`  | 1,805 | 1e-14 | — | Binary vega (signed) |

**Futures** (`Futures.sol`):

| Function | Gas | Max abs error | Max rel error | Description |
| :------- | --: | ------------: | ------------: | :---------- |
| `futurePrice` | 400 | 1.2e-9 | 2e-12 | `spot · e^(rt)` |

*Bounds enforced by the test suite — the `MAX_*_ERROR_*` constants in [`constants/Constants.mjs`](constants/Constants.mjs). **Black-Scholes** uses the same dual metric as the math primitives: **relative** where `|result| ≥ 1`, **absolute** where `< 1` — so each function carries a rel bound plus an abs bound for its sub-1 tail (e.g. deep-OTM prices below $1). `delta ∈ [−1, 1]` is abs-only, and `impliedVolatility` is a round-trip whose rel bound is its Newton-Raphson convergence target. Option prices are on a $1,000 spot, `theta` per day, `vega` per 1% vol. **Black-76** (options on a future) mirrors Black-Scholes exactly — same dual metric and per-function conventions, on a $1,000 future. **Binaries** (unit payout, every value ≤ 1) are abs-only. **Futures** price scales with spot, so the bound is **relative** (`2e-12`, scale-invariant); the absolute figure is quoted at a $1,000 spot.*

### Interest & rates — `Rates` (Rates.sol)

| Function | Gas | Max abs error | Max rel error | Description |
| :------- | --: | ------------: | ------------: | :---------- |
| `compoundInterest`       | 425     |       — | 5.4e-14 | Continuous compounding: `P · e^(rt)` |
| `presentValue`           | 477     |       — | 5.4e-14 | Discounting: `FV · e^(−rt)` |
| `logReturn`              | 600     |       — | 1.6e-15 | `ln(currentPrice / previousPrice)` |
| `continuousToDiscrete`   | 375     |   1e-15 |       — | `e^apr − 1` (APR → APY) |
| `discreteToContinuous`   | 574     |   1e-15 |       — | `ln(1 + apy)` (APY → APR) |
| `yieldToMaturity`        | 736     |       — | 5.4e-14 | Zero-coupon YTM (closed form) |
| `internalRateOfReturn`   | 16k–47k |       — |    1e-9 | IRR via Newton-Raphson (cost scales with cashflow count) |

*Bounds enforced by the test suite — the constants in [`constants/Constants.mjs`](constants/Constants.mjs). Compounding and discounting inherit `exp`'s relative bound, `logReturn` inherits `ln`'s. The two rate conversions are bounded **absolutely** (`1e-15`) because they run a Taylor branch through their root at `r = 0`, where relative error is undefined. `internalRateOfReturn` is bounded by its Newton-Raphson convergence tolerance.*

### Statistics — `Statistics` (Statistics.sol)

| Function | Gas | Max abs error | Max rel error | Description |
| :------- | --: | ------------: | ------------: | :---------- |
| `geometricMean`            | 284                |       — | 2.2e-14 | `sqrt(a · b)` — Uniswap V2 invariant |
| `mean`                     | 6,980 @ 30 elem    |       — |   1e-15 | Arithmetic mean |
| `stdDev`                   | 15,252 @ 30 elem   |       — | 2.2e-14 | Sample std. dev. (Bessel-corrected) |
| `weightedAverage`          | 15,687 @ 30 elem   |       — |   1e-15 | Σ(v·w) / Σ(w) |
| `historicalVolatility`     | 25,820 @ 30 prices |       — | 2.2e-14 | Annualized vol from log returns |
| `sharpeRatio`              | 25,958 @ 30 prices |       — | 2.2e-14 | Risk-adjusted return |
| `maxDrawdown`              | 15,470 @ 30 prices |       — |   1e-15 | Peak-to-trough decline |
| `valueAtRisk`              | 34,531 @ 30 prices |       — | 2.2e-14 | NumPy-compatible linear interpolation |
| `conditionalValueAtRisk`   | 31,889 @ 30 prices |       — | 2.2e-14 | Expected shortfall (left tail mean) |

*Bounds enforced by the test suite — the constants in [`constants/Constants.mjs`](constants/Constants.mjs). All results are ≥ 1 in practice, so relative error is the metric throughout. `1e-15` marks arithmetic-only aggregation (essentially exact, at IEEE 754 machine epsilon); `2.2e-14` covers the multi-step paths (variance → vol → Sharpe) that accumulate rounding. `valueAtRisk` is validated against `simple-statistics`.*

## Testing

Two independent layers:

- **Hardhat** — 759 tests validating against external JavaScript references (`Math`, `math-erf`, `black-scholes`, `greeks`, `simple-statistics`) at concrete points across the operational domain, plus strict-equality gas-regression assertions on every performance test.
- **Foundry** — 116 mathematical properties × 32,000 random runs each = **3,712,000 random executions per CI run**. Validates the algebraic structure (round-trips, monotonicity, identities, output bounds, symmetries) with automatic counterexample shrinking.

875 total tests. Run with `npm test`. Sources live at [`test/hardhat/`](test/hardhat/) and [`test/foundry/`](test/foundry/). Per-module test breakdowns on the [Documentation page](https://defimath.com/docs/#testing).

## Precision

Every function is validated against trusted JavaScript reference implementations: `black-scholes`, `greeks`, `math-erf`, and `simple-statistics`. Per-function error figures appear in the tables above; the full benchmark suite — including head-to-head precision vs. competing libraries — lives in [defimath-compare](https://github.com/MerkleBlue/defimath-compare).

## License

MIT.
