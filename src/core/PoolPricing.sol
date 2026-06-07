// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "./PoolState.sol";
import "../oracle/OracleRouter.sol";

abstract contract PoolPricing is PoolState {
    function _isHealthy(address user) internal view returns (bool) {
        uint256 collateralValue = _collateralValueInBorrowToken(user);
        uint256 borrowValue = borrowBalanceOf(user);
        if (borrowValue == 0) return true;
        return borrowValue * 10000 <= collateralValue * collateralFactorBps;
    }

    /// @notice returns real current borrow balance of `user` (including accrued interest)
    function borrowBalanceOf(address user) public view returns (uint256) {
        if (address(debtToken) == address(0)) return 0;
        try debtToken.balanceOf(user) returns (uint256 bal) {
            return bal;
        } catch {
            return 0;
        }
    }

    /// @notice returns collateral value of user denominated in borrow token (scaled to 1e18)
    function _collateralValueInBorrowToken(address user) internal view returns (uint256) {
        uint256 collAmt = collateralBalance[user];
        if (collAmt == 0) return 0;

        uint256 price = _priceTokenAinTokenB(address(collateralToken), address(borrowToken));
        uint8 decColl = collateralToken.decimals();
        uint256 amtScaled = collAmt * (10 ** (18 - decColl));
        return (amtScaled * price) / 1e18;
    }

    /// @notice price of tokenA in terms of tokenB, scaled to 1e18
    function _priceTokenAinTokenB(address tokenA, address tokenB) internal view returns (uint256) {
        if (tokenA == address(collateralToken) && tokenB == address(borrowToken)) {
            return OracleRouter.priceTokenAinTokenB(
                aggCollateral, heartbeatCollateral, aggBorrow, heartbeatBorrow, twapOracle
            );
        }

        if (tokenA == address(borrowToken) && tokenB == address(collateralToken)) {
            uint256 p = OracleRouter.priceTokenAinTokenB(
                aggCollateral, heartbeatCollateral, aggBorrow, heartbeatBorrow, twapOracle
            );
            if (p == 0) return 0;
            return (1e36) / p;
        }

        if (address(twapOracle) != address(0)) {
            try twapOracle.consult(tokenA, tokenB, 1e18) returns (uint256 out) {
                return out;
            } catch {
                return 0;
            }
        }

        return 0;
    }
}
