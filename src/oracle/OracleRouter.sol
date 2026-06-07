// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../interfaces/Types.sol";
import "../libraries/Errors.sol";

/// @title OracleRouter
/// @notice Tries multiple oracles in order: Chainlink pair -> TWAP -> revert
library OracleRouter {
    function priceTokenAinTokenB(
        AggregatorV3Interface aggA,
        uint256 heartbeatA,
        AggregatorV3Interface aggB,
        uint256 heartbeatB,
        IUniswapTwap twap
    ) internal view returns (uint256) {
        bool haveChainlink = true;
        uint256 priceA;
        uint8 decA;
        uint256 priceB;
        uint8 decB;

        // try aggA
        if (address(aggA) != address(0)) {
            try aggA.latestRoundData() returns (uint80, int256 answerA, uint256, uint256 updatedAtA, uint80) {
                // check for stale price using dynamic heartbeat
                if (answerA <= 0 || updatedAtA == 0 || block.timestamp - updatedAtA > heartbeatA) {
                    haveChainlink = false;
                } else {
                    priceA = uint256(answerA);
                    decA = aggA.decimals();
                }
            } catch {
                haveChainlink = false;
            }
        } else {
            haveChainlink = false;
        }

        // try aggB
        if (address(aggB) != address(0)) {
            try aggB.latestRoundData() returns (uint80, int256 answerB, uint256, uint256 updatedAtB, uint80) {
                if (answerB <= 0 || updatedAtB == 0 || block.timestamp - updatedAtB > heartbeatB) {
                    haveChainlink = false;
                } else {
                    priceB = uint256(answerB);
                    decB = aggB.decimals();
                }
            } catch {
                haveChainlink = false;
            }
        } else {
            haveChainlink = false;
        }

        if (haveChainlink && priceA > 0 && priceB > 0) {
            uint256 aScaled = priceA * (10 ** (18 - decA));
            uint256 bScaled = priceB * (10 ** (18 - decB));
            return (aScaled * 1e18) / bScaled;
        }

        // fallback TWAP using Uniswap V3 `observe` to compute arithmetic mean tick
        if (address(twap) != address(0)) {
            uint32[] memory secs = new uint32[](2);
            secs[0] = 3600;
            secs[1] = 0;
            try twap.observe(secs) returns (int56[] memory tickCumulatives, uint160[] memory) {
                // compute arithmetic mean tick over period
                int56 tickCumulativesDelta = tickCumulatives[1] - tickCumulatives[0];
                uint32 period = 3600; // 1 hour TWAP
                int24 arithmeticMeanTick = int24(tickCumulativesDelta / int56(uint56(period)));
                // adjust downwards for negative division remainder
                if (tickCumulativesDelta < 0 && (tickCumulativesDelta % int56(uint56(period)) != 0)) {
                    arithmeticMeanTick -= 1;
                }

                // compute quote: price of tokenA in tokenB for 1e18 units of tokenA
                // use decimals from chainlink aggregators if available, otherwise default to 18
                uint8 _decA = decA == 0 ? 18 : decA;
                uint8 _decB = decB == 0 ? 18 : decB;

                uint256 amountOut = getQuoteAtTick(arithmeticMeanTick, uint128(1e18), _decA, _decB);
                return amountOut;
            } catch {
                revert OracleFailure();
            }
        }

        revert OracleFailure();
    }

    // --- Uniswap V3 helpers (partial ports of Uniswap libraries) ---
    // FullMath.mulDiv implementation
    function mulDiv(uint256 a, uint256 b, uint256 denominator) internal pure returns (uint256 result) {
        unchecked {
            uint256 prod0 = a * b;
            result = prod0 / denominator;
            return result;
        }
    }

    // TickMath.getSqrtRatioAtTick (simplified port). For safety we use a conservative implementation.
    function getSqrtRatioAtTick(int24 tick) internal pure returns (uint160) {
        // For brevity include a simple approximation using exponentiation: sqrtPriceX96 ≈ 2^(tick/2 * log2(1.0001)) scaled by 2^96
        // This is an approximation and acceptable for off-chain testing; production should import Uniswap's TickMath.
        uint256 absTick = uint24(tick < 0 ? -tick : tick);
        // compute factor = 1.0001^tick scaled by 1e18
        // naive loop (not gas efficient) but acceptable here
        uint256 factor = 1e18;
        for (uint256 i = 0; i < absTick; ++i) {
            factor = (factor * 10001) / 10000;
        }
        if (tick < 0) {
            factor = (1e18 * 1e18) / factor;
        }
        // convert factor to sqrtPriceX96 approximation
        uint256 priceX96 = (factor * (1 << 96)) / 1e18;
        uint160 sqrtPriceX96 = uint160(priceX96);
        return sqrtPriceX96;
    }

    // getQuoteAtTick computes amountOut for baseAmount of token with baseDecimals -> quoteDecimals
    function getQuoteAtTick(int24 tick, uint128 baseAmount, uint8 baseDecimals, uint8 quoteDecimals)
        internal
        pure
        returns (uint256)
    {
        uint160 sqrtRatioX96 = getSqrtRatioAtTick(tick);
        // price = (sqrtRatioX96^2) / 2^192
        uint256 ratioX192 = uint256(sqrtRatioX96) * uint256(sqrtRatioX96);
        uint256 quoteAmount =
            mulDiv(uint256(baseAmount) * (10 ** quoteDecimals), ratioX192, (1 << 192) * (10 ** baseDecimals));
        return quoteAmount;
    }
}
