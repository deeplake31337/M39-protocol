// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

library MathUtils {
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a >= b ? a : b;
    }

    function clamp(uint256 x, uint256 minVal, uint256 maxVal) internal pure returns (uint256) {
        if (x < minVal) return minVal;
        if (x > maxVal) return maxVal;
        return x;
    }

    /// @notice Calculates the compounded interest using Taylor's expansion.
    /// @param rate The interest rate in ray (1e27) per second.
    /// @param lastUpdateTimestamp The timestamp of the last update.
    /// @param currentTimestamp The current timestamp.
    /// @return The interest compounded over the time period in ray.
    function calculateCompoundedInterest(uint256 rate, uint256 lastUpdateTimestamp, uint256 currentTimestamp)
        internal
        pure
        returns (uint256)
    {
        uint256 exp = currentTimestamp - lastUpdateTimestamp;
        if (exp == 0) return 1e27;

        uint256 expMinusOne = exp - 1;
        uint256 expMinusTwo = exp > 2 ? exp - 2 : 0;

        uint256 basePowerTwo = (rate * rate) / 1e27;
        uint256 basePowerThree = (basePowerTwo * rate) / 1e27;

        uint256 secondTerm = (exp * expMinusOne * basePowerTwo) / 2;
        uint256 thirdTerm = (exp * expMinusOne * expMinusTwo * basePowerThree) / 6;

        return 1e27 + (rate * exp) + secondTerm + thirdTerm;
    }
}
