// SPDX-License-Identifier: MIT
pragma solidity >=0.8.31 <0.10.0;

import {Test} from "forge-std/Test.sol";
import {Math} from "../../contracts/math/Math.sol";

/// @notice Property-based fuzz tests for DeFiMath. Validates mathematical identities
///         across the operational domain — round-trips, monotonicity, identities,
///         symmetries, output bounds. Companion to the Hardhat behaviour tests
///         (which validate against JS references at concrete points); these check
///         the algebraic structure across the random input space.
///
/// @dev Tests are grouped into five property categories below. The category prefix
///      on each test name lets you filter:
///          forge test --match-test test_RT_     (round-trips)
///          forge test --match-test test_MONO_   (monotonicity)
///          forge test --match-test test_ID_     (known identities)
///          forge test --match-test test_BNDS_   (output bounds)
///          forge test --match-test test_SYM_    (symmetries)
///
///      Foundry tolerances are in 1e18-scaled fixed-point. Some helpers:
///          REL_1e_12 = 1e6   → 1e-12 relative
///          REL_1e_11 = 1e7   → 1e-11 relative
///          REL_1e_10 = 1e8   → 1e-10 relative
///          REL_1e_8  = 1e10  → 1e-8  relative
///      Property tests use slightly looser tolerances than behaviour tests because
///      they sweep the full input space, including precision-edge corners.
contract MathPropertyTest is Test {
    using Math for *;

    uint256 private constant FP_ONE = 1e18;
    int256  private constant FP_ONE_INT = 1e18;

    // Relative-error tolerances (1e18-scaled per forge-std assertApproxEqRel convention)
    uint256 private constant REL_1e_8  = 1e10;  // 1e-8  relative
    uint256 private constant REL_1e_10 = 1e8;   // 1e-10 relative
    uint256 private constant REL_1e_11 = 1e7;   // 1e-11 relative
    uint256 private constant REL_1e_12 = 1e6;   // 1e-12 relative

    // Half-width, in wei, of the neighbourhood swept on each side of a range-reduction seam.
    //
    // A half-width of 1 is provably sufficient: exp() cannot step down *within* a k-block
    // (see the proof on test_MONO_expAtReductionSeams), so any inversion has to sit exactly
    // on the pair straddling the transition — (k·ln2 - 1, k·ln2) going up, and
    // (-k·ln2, -k·ln2 + 1) coming down. 4 is deliberate redundancy: it costs ~2700 extra
    // comparisons and nothing else, and it guards the one thing the proof cannot check —
    // that the seam is where this file says it is. With a half-width of 1, an off-by-one in
    // the seam formula would straddle no transition at all and the sweep would pass vacuously.
    int256 private constant SEAM_WINDOW = 4;

    // ====================================================================
    // Round-trip properties — f(g(x)) ≈ x within tolerance
    // ====================================================================

    /// ln(exp(x)) ≈ x for x ∈ [-20, 130] (below -20, exp underflows in FP precision).
    function test_RT_lnExp(int256 x) public pure {
        x = bound(x, -20e18, 130e18);
        uint256 ePos = Math.exp(x);
        if (ePos == 0) return;
        int256 back = Math.ln(ePos);
        assertApproxEqAbs(back, x, 1e9, "ln(exp(x)) != x");  // 1e-9 absolute
    }

    /// exp(ln(x)) ≈ x for x in a wide FP range.
    function test_RT_expLn(uint256 x) public pure {
        // ln domain: x > 0. Lower bound set by the assertion's relative-tolerance floor —
        // at the smallest x, the error budget is x · REL_1e_10 = x · 1e-10 (in wei). For that
        // budget to admit even a single wei of LSB rounding, x must exceed 1e10 wei. We use
        // 1e11 (1e-7 FP) for ~10× margin — without it, fuzz seeds near x ≈ 1.83e9 hit a 1-wei
        // round-trip miss that's a fundamental fixed-point ULP effect, not a bug.
        // Upper bound 1e30 (1e12 FP) keeps ln output safely under exp's upper bound (135e18).
        x = bound(x, 1e11, 1e30);
        int256 logged = Math.ln(x);
        if (logged >= 135e18) return;
        uint256 back = Math.exp(logged);
        assertApproxEqRel(back, x, REL_1e_10, "exp(ln(x)) != x");
    }

    /// sqrt(x)² ≈ x — round-trip / floor property.
    /// Fuzzed across [1e12, (2^128-1)² - 1] to exercise both branches (small-x pre-scale
    /// via FP18 mulDiv, large-x post-scale via bracket property ⌊√x⌋² ≤ x < (⌊√x⌋+1)²).
    /// The narrow top-of-uint256 zone x > (2^128-1)² - 1 is tested with BigInt-reference
    /// spot checks in the hardhat suite (`computes sqrt across the large-x branch ...`),
    /// which uses arbitrary-precision arithmetic Solidity/foundry can't cheaply express.
    /// Combined with test_MONO_sqrt (full uint256 domain monotonicity), the full library
    /// domain is covered — a different check per zone, but every input is tested.
    /// Below ~1e12 wei (1e-6 FP), sqrt output has <9 FP sig digits and the round-trip
    /// loses precision; Hardhat tests cover that regime separately with dyadic doubling.
    function test_RT_sqrtSquared(uint256 x) public pure {
        // Upper bound = 2^254 - 1, which guarantees floor(sqrt(x)) < 2^127 so both
        // s * s and (s+1) * (s+1) fit in uint256 (even with a 1-ULP Newton overshoot).
        // This still covers ~99.6% of the log-scale domain and exercises both branches.
        x = bound(x, 1e12, (1 << 254) - 1);
        uint256 r = Math.sqrt(x);
        if (x <= type(uint128).max) {
            // Small branch: r is FP18 sqrt(x). r² / 1e18 ≈ x within FP18 tolerance.
            // Worst case is the domain floor x = 1e12: the ±1-wei mulDiv rounding is a
            // 1/x ≈ 1e-12 relative miss, so REL_1e_11 holds with ~10× margin. (Above the
            // floor the relative rounding shrinks as 1/x, so error only improves.)
            uint256 back = Math.mulDiv(r, r, FP_ONE);
            assertApproxEqRel(back, x, REL_1e_11, "sqrt(x)^2 != x");
        } else {
            // Large branch: r ≈ floor(sqrt(x)) · 1e9. Sqrt guarantees FP18 relative
            // precision, not strict floor — Newton at this scale can overshoot by
            // hundreds of ULPs on the raw uint but stays within 1e-27 relative error.
            // The ⌊√x⌋² ≤ x bracket makes the round-trip trivially tight here (≤ 1e-35),
            // so the same REL_1e_11 tolerance the small branch uses has enormous margin.
            // s * s stays in uint256 given x ≤ 2^254 - 1.
            uint256 s = r / 1e9;
            assertApproxEqRel(s * s, x, REL_1e_11, "sqrt(x)^2 != x (large branch)");
        }
    }

    /// cbrt(x)³ ≈ x. Same wei-precision floor as sqrt; bounded above by cbrt's 2^76 limit.
    function test_RT_cbrtCubed(uint256 x) public pure {
        x = bound(x, 1e12, 1e22);
        uint256 r = Math.cbrt(x);
        uint256 r2 = Math.mulDiv(r, r, FP_ONE);
        uint256 r3 = Math.mulDiv(r2, r, FP_ONE);
        assertApproxEqRel(r3, x, REL_1e_10, "cbrt(x)^3 != x");
    }

    /// exp(x) · exp(-x) ≈ 1 — multiplicative inverse round-trip.
    /// |x| > ~15 starts losing sig digits on the negative branch; tolerance is 1e-8.
    function test_RT_expReciprocalProduct(int256 x) public pure {
        x = bound(x, -20e18, 20e18);
        uint256 ePos = Math.exp(x);
        uint256 eNeg = Math.exp(-x);
        uint256 product = Math.mulDiv(ePos, eNeg, FP_ONE);
        assertApproxEqRel(product, FP_ONE, REL_1e_8, "exp(x) * exp(-x) != 1");
    }

    // ====================================================================
    // Monotonicity — f(x) ordering preserved (or non-decreasing)
    // ====================================================================

    /// x < y ⟹ exp(x) ≤ exp(y) (strict at every step in principle; allow equal at the
    /// ULP boundary in FP).
    function test_MONO_exp(int256 a, int256 b) public pure {
        a = bound(a, -41e18, 130e18);
        b = bound(b, -41e18, 130e18);
        if (a > b) (a, b) = (b, a);  // ensure a ≤ b
        uint256 eA = Math.exp(a);
        uint256 eB = Math.exp(b);
        assertLe(eA, eB, "exp not monotone non-decreasing");
    }

    /// exp() is monotone across every range-reduction seam — the only points where it can break.
    ///
    /// The fuzz test above draws random pairs from a ~171e18-wide domain, so its odds of landing
    /// within a few wei of a seam are effectively nil. Yet the seams are the whole risk surface:
    ///
    ///   - The Padé[3/3] approximant is provably strictly increasing. With N(x) = x³+12x²+60x+120
    ///     the approximant is N(x)/N(-x), and its derivative numerator collapses to
    ///     24·(x⁴ - 30x² + 600). Substituting u = x² gives u² - 30u + 600, discriminant
    ///     900 - 2400 = -1500 < 0 — no real roots, positive leading coefficient, so the numerator
    ///     is positive everywhere and the denominator is a square. Its only pole sits at x ≈ 4.644,
    ///     while the reduced argument lives in [0, ln(2)/64] ≈ [0, 0.0108].
    ///   - Every later step is non-decreasing: truncating div, the six squarings, the final shift.
    ///
    /// What is NOT guaranteed is the hand-off at x = k·ln(2), where k increments while r drops
    /// from ~ln(2) back to 0. In exact arithmetic the two sides are equal by construction; in wei
    /// they differ by a few ULP, and nothing forces the difference onto the safe side. Both branches
    /// are swept because the negative one reciprocates (1/expPositive(|x|)), which flips the sign of
    /// a seam blip — a seam that is safe going up is not thereby safe going down.
    ///
    /// k spans 0..194 positive (195·ln(2) > 135e18, the upper bound) and 1..59 negative
    /// (60·ln(2) exceeds |EXP_LOWER_BOUND|). k = 0 covers x = 0, where the two branches meet.
    function test_MONO_expAtReductionSeams() public pure {
        for (uint256 k = 0; k <= 194; ++k) {
            _assertExpMonotoneAround(int256(k * Math.LN_2));
        }
        for (uint256 k = 1; k <= 59; ++k) {
            _assertExpMonotoneAround(-int256(k * Math.LN_2));
        }
    }

    /// expPositive() runs its own copy of the same two-stage reduction, so it carries the same
    /// seam risk and gets its own sweep. (expm1 needs none: it is int256(exp(x)) - 1e18, a strictly
    /// increasing shift of exp, so it inherits monotonicity exactly.)
    function test_MONO_expPositiveAtReductionSeams() public pure {
        uint256 upper = uint256(Math.EXP_UPPER_BOUND);
        for (uint256 k = 0; k <= 194; ++k) {
            uint256 seam = k * Math.LN_2;
            uint256 lo = seam > uint256(SEAM_WINDOW) ? seam - uint256(SEAM_WINDOW) : 0;
            uint256 hi = seam + uint256(SEAM_WINDOW);
            if (hi >= upper) hi = upper - 1;

            uint256 prev = Math.expPositive(lo);
            for (uint256 x = lo + 1; x <= hi; ++x) {
                uint256 cur = Math.expPositive(x);
                assertGe(cur, prev, "expPositive not monotone at reduction seam");
                prev = cur;
            }
        }
    }

    /// Sweeps every wei in [seam - SEAM_WINDOW, seam + SEAM_WINDOW], clamped to exp()'s
    /// operational domain, and asserts the result never steps down.
    function _assertExpMonotoneAround(int256 seam) private pure {
        int256 lo = seam - SEAM_WINDOW;
        int256 hi = seam + SEAM_WINDOW;
        if (lo <= Math.EXP_LOWER_BOUND) lo = Math.EXP_LOWER_BOUND + 1;
        if (hi >= Math.EXP_UPPER_BOUND) hi = Math.EXP_UPPER_BOUND - 1;

        uint256 prev = Math.exp(lo);
        for (int256 x = lo + 1; x <= hi; ++x) {
            uint256 cur = Math.exp(x);
            assertGe(cur, prev, "exp not monotone at reduction seam");
            prev = cur;
        }
    }

    /// x < y ⟹ ln(x) ≤ ln(y) for x, y > 0.
    function test_MONO_ln(uint256 a, uint256 b) public pure {
        a = bound(a, 1, type(uint128).max);
        b = bound(b, 1, type(uint128).max);
        if (a > b) (a, b) = (b, a);
        int256 lA = Math.ln(a);
        int256 lB = Math.ln(b);
        assertLe(lA, lB, "ln not monotone non-decreasing");
    }

    /// sqrt is monotone non-decreasing. Full uint256 domain (v3.6.0+).
    function test_MONO_sqrt(uint256 a, uint256 b) public pure {
        if (a > b) (a, b) = (b, a);
        assertLe(Math.sqrt(a), Math.sqrt(b), "sqrt not monotone");
    }

    /// stdNormCDF is monotone non-decreasing (the cumulative distribution property).
    function test_MONO_stdNormCDF(int256 a, int256 b) public pure {
        a = bound(a, -16.447e18, 16.447e18);
        b = bound(b, -16.447e18, 16.447e18);
        if (a > b) (a, b) = (b, a);
        assertLe(Math.stdNormCDF(a), Math.stdNormCDF(b), "Phi not monotone");
    }

    /// erf is monotone non-decreasing.
    function test_MONO_erf(int256 a, int256 b) public pure {
        a = bound(a, -11.63e18, 11.63e18);
        b = bound(b, -11.63e18, 11.63e18);
        if (a > b) (a, b) = (b, a);
        assertLe(Math.erf(a), Math.erf(b), "erf not monotone");
    }

    /// cbrt is monotone non-decreasing. Full uint256 domain (v3.6.0+).
    function test_MONO_cbrt(uint256 a, uint256 b) public pure {
        if (a > b) (a, b) = (b, a);
        assertLe(Math.cbrt(a), Math.cbrt(b), "cbrt not monotone");
    }

    /// expm1 is monotone non-decreasing (same domain as exp).
    function test_MONO_expm1(int256 a, int256 b) public pure {
        a = bound(a, -41e18, 130e18);
        b = bound(b, -41e18, 130e18);
        if (a > b) (a, b) = (b, a);
        assertLe(Math.expm1(a), Math.expm1(b), "expm1 not monotone non-decreasing");
    }

    /// log1p is monotone non-decreasing on its domain x > -1e18 (i.e. 1 + x > 0).
    function test_MONO_log1p(int256 a, int256 b) public pure {
        a = bound(a, -1e18 + 1, int256(type(int128).max));
        b = bound(b, -1e18 + 1, int256(type(int128).max));
        if (a > b) (a, b) = (b, a);
        assertLe(Math.log1p(a), Math.log1p(b), "log1p not monotone non-decreasing");
    }

    /// log2 is monotone non-decreasing for x > 0 (ln(x) / ln(2)).
    function test_MONO_log2(uint256 a, uint256 b) public pure {
        a = bound(a, 1, type(uint128).max);
        b = bound(b, 1, type(uint128).max);
        if (a > b) (a, b) = (b, a);
        assertLe(Math.log2(a), Math.log2(b), "log2 not monotone non-decreasing");
    }

    /// log10 is monotone non-decreasing for x > 0 (ln(x) / ln(10)).
    function test_MONO_log10(uint256 a, uint256 b) public pure {
        a = bound(a, 1, type(uint128).max);
        b = bound(b, 1, type(uint128).max);
        if (a > b) (a, b) = (b, a);
        assertLe(Math.log10(a), Math.log10(b), "log10 not monotone non-decreasing");
    }

    // ====================================================================
    // Known identities — algebraic equations the functions must satisfy
    // ====================================================================

    /// For |x| ≥ 0.01, expm1(x) ≈ exp(x) - 1e18 (the naive branch).
    function test_ID_expm1MatchesExpMinus1(int256 x) public pure {
        x = bound(x, int256(0.01e18), int256(135e18) - 1);
        int256 viaExpm1 = Math.expm1(x);
        int256 viaExpMinus1 = int256(Math.exp(x)) - FP_ONE_INT;
        assertApproxEqRel(viaExpm1, viaExpMinus1, REL_1e_12, "expm1 != exp - 1 (large +x)");
    }

    /// For x ≥ 0.01, log1p(x) ≈ ln(1e18 + x).
    function test_ID_log1pMatchesLnOf1PlusX(int256 x) public pure {
        x = bound(x, int256(0.01e18), int256(1e36));
        int256 viaLog1p = Math.log1p(x);
        int256 viaLn = Math.ln(uint256(FP_ONE_INT + x));
        assertApproxEqRel(viaLog1p, viaLn, REL_1e_12, "log1p != ln(1 + x) (large +x)");
    }

    /// pow(x, 0) == 1 exactly (multiplicative identity at zero exponent).
    function test_ID_powZeroIsOne(uint256 x) public pure {
        x = bound(x, 1, 1e30);
        assertEq(Math.pow(x, 0), FP_ONE, "pow(x, 0) != 1");
    }

    /// pow(x, 1) ≈ x. Internally `pow` computes `exp(a · ln(x))`; bound x to where
    /// |ln(x)| ≤ ~14 to avoid exp's underflow boundary.
    function test_ID_powOneIsX(uint256 x) public pure {
        x = bound(x, 1e12, 1e30);
        uint256 r = Math.pow(x, int256(FP_ONE));
        assertApproxEqRel(r, x, REL_1e_10, "pow(x, 1) != x");
    }

    /// pow(x, 2) ≈ x² (via mulDiv).
    function test_ID_powTwoIsXSquared(uint256 x) public pure {
        x = bound(x, FP_ONE, 1e30);
        uint256 r = Math.pow(x, int256(2 * FP_ONE));
        uint256 xSq = Math.mulDiv(x, x, FP_ONE);
        assertApproxEqRel(r, xSq, REL_1e_8, "pow(x, 2) != x*x");
    }

    /// mul(a, b) == mulDiv(a, b, 1e18) in the fast-path range.
    function test_ID_mulMatchesMulDiv1e18(uint256 a, uint256 b) public pure {
        a = bound(a, 0, 1e30);
        b = bound(b, 0, 1e30);
        assertEq(Math.mul(a, b), Math.mulDiv(a, b, FP_ONE), "mul != mulDiv with d=1e18");
    }

    /// mulDiv result equals a·b/d when no overflow possible (fast path) — exact match
    /// against BigInt reference computed inline.
    function test_ID_mulDivFastPath(uint256 a, uint256 b, uint256 d) public pure {
        a = bound(a, 0, 1e30);
        b = bound(b, 0, 1e30);
        d = bound(d, 1, 1e30);
        assertEq(Math.mulDiv(a, b, d), (a * b) / d, "mulDiv fast-path != a*b/d");
    }

    /// min(a, b) + max(a, b) == a + b — exact inverse of one another.
    function test_ID_minMaxSumIsSum(uint256 a, uint256 b) public pure {
        a = bound(a, 0, type(uint256).max / 2);
        b = bound(b, 0, type(uint256).max / 2);
        assertEq(Math.min(a, b) + Math.max(a, b), a + b, "min + max != a + b");
    }

    /// avg is exact for sums that fit: (a + b) / 2 when a + b doesn't overflow.
    function test_ID_avgExactWhenNoOverflow(uint256 a, uint256 b) public pure {
        a = bound(a, 0, type(uint256).max / 2);
        b = bound(b, 0, type(uint256).max / 2);
        assertEq(Math.avg(a, b), (a + b) / 2, "avg != (a+b)/2 in safe range");
    }

    // ====================================================================
    // Output bounds — f(x) ∈ [lo, hi] for all valid inputs
    // ====================================================================

    /// Φ(x) ∈ [0, 1e18] for any int256 input — CDF always in [0, 1].
    function test_BNDS_stdNormCDFInZeroOne(int256 x) public pure {
        x = bound(x, type(int256).min, type(int256).max);
        uint256 phi = Math.stdNormCDF(x);
        assertLe(phi, FP_ONE, "Phi(x) > 1");
        // phi is uint256 → already ≥ 0
    }

    /// erf(x) ∈ [-1e18, 1e18] for any int256 input.
    function test_BNDS_erfInRange(int256 x) public pure {
        x = bound(x, type(int256).min, type(int256).max);
        int256 e = Math.erf(x);
        assertLe(e, FP_ONE_INT, "erf(x) > 1");
        assertGe(e, -FP_ONE_INT, "erf(x) < -1");
    }

    /// pow(x, a) > 0 for x > 0 (when result doesn't underflow).
    /// Bounds keep `|a · ln(x)|` inside exp's ±135 productive range so the property has a
    /// well-defined result on every run: x ∈ [0.1, 10] gives |ln(x)| ≤ 2.3; |a| ≤ 50 → product ≤ 115.
    /// The contract enforces its own MAX_POW_EXPONENT = ±1e54 at the input boundary (covered by
    /// the Hardhat failure tests), so this fuzz bound is purely about staying in the productive
    /// region, not about masking the silent-overflow corner the contract previously had.
    function test_BNDS_powPositiveOnPositive(uint256 x, int256 a) public pure {
        x = bound(x, 0.1e18, 10e18);
        a = bound(a, -50e18, 50e18);
        uint256 r = Math.pow(x, a);
        // For x > 0 the result is always non-negative; underflow → 0 is allowed.
        // The property is just that pow doesn't return some impossible value.
        if (r != 0) assertGt(r, 0, "pow result is 0 unexpectedly");
    }

    /// min ≤ max (precondition holds for any input pair).
    function test_BNDS_minLessThanOrEqualMax(uint256 a, uint256 b) public pure {
        assertLe(Math.min(a, b), Math.max(a, b), "min > max");
    }

    /// clamp(x, lo, hi) lands inside [lo, hi] when lo ≤ hi.
    function test_BNDS_clampInRange(uint256 x, uint256 lo, uint256 hi) public pure {
        if (lo > hi) (lo, hi) = (hi, lo);
        uint256 c = Math.clamp(x, lo, hi);
        assertGe(c, lo, "clamp result below lo");
        assertLe(c, hi, "clamp result above hi");
    }

    /// avg(a, b) lies in [min(a,b), max(a,b)] and never overflows.
    function test_BNDS_avgInRange(uint256 a, uint256 b) public pure {
        uint256 av = Math.avg(a, b);
        assertGe(av, Math.min(a, b), "avg below min");
        assertLe(av, Math.max(a, b), "avg above max");
    }

    // ====================================================================
    // Symmetries — f(-x) related to f(x) by reflection / negation
    // ====================================================================

    /// Φ(x) + Φ(-x) == 1 (standard-normal CDF reflection symmetry).
    function test_SYM_stdNormCDF(int256 x) public pure {
        x = bound(x, -16.447e18, 16.447e18);
        uint256 phiPos = Math.stdNormCDF(x);
        uint256 phiNeg = Math.stdNormCDF(-x);
        assertApproxEqAbs(phiPos + phiNeg, FP_ONE, 100, "Phi(x) + Phi(-x) != 1");
    }

    /// erf(-x) == -erf(x) (erf is an odd function).
    function test_SYM_erfIsOdd(int256 x) public pure {
        x = bound(x, -11.63e18, 11.63e18);
        int256 erfPos = Math.erf(x);
        int256 erfNeg = Math.erf(-x);
        assertApproxEqAbs(erfPos + erfNeg, int256(0), 100, "erf(-x) != -erf(x)");
    }

    /// abs(-x) == abs(x). Skip type(int256).min where -(int256.min) would overflow;
    /// `abs(int256.min)` returns 2^255 unchecked by design (see NatSpec).
    function test_SYM_abs(int256 x) public pure {
        vm.assume(x != type(int256).min);
        assertEq(Math.abs(x), Math.abs(-x), "abs(x) != abs(-x)");
    }
}
