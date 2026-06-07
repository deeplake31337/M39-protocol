// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "./PoolPricing.sol";
import "../libraries/MathUtils.sol";

abstract contract PoolInterest is PoolPricing {
    /// @notice accrue interest since last accrual; distributes interest between reserve (protocol) and suppliers
    function _accrueInterest() internal {
        uint256 ts = block.timestamp;
        if (ts == lastAccrualTimestamp) return;

        uint256 totalBorrowScaledLocal = _totalScaledBorrowSupply();
        if (totalBorrowScaledLocal == 0) {
            lastAccrualTimestamp = ts;
            return;
        }

        annualBorrowRateBps = _calcBorrowRate();

        uint256 prevIndex = borrowIndex;
        uint256 ratePerSecondRay = (annualBorrowRateBps * RAY) / 10000 / SECONDS_PER_YEAR;
        uint256 interestFactorRay = MathUtils.calculateCompoundedInterest(ratePerSecondRay, lastAccrualTimestamp, ts);
        uint256 newIndex = (prevIndex * interestFactorRay) / RAY;
        borrowIndex = newIndex;

        uint256 prevTotalBorrows = (totalBorrowScaledLocal * prevIndex) / RAY;
        uint256 newTotalBorrows = (totalBorrowScaledLocal * newIndex) / RAY;
        if (newTotalBorrows > prevTotalBorrows) {
            _distributeInterest(newTotalBorrows - prevTotalBorrows, ts);
        }

        lastAccrualTimestamp = ts;
    }

    function _calcBorrowRate() internal view returns (uint256) {
        uint256 totalScaledLocal = _totalScaledBorrowSupply();
        uint256 totalBorrows = (totalScaledLocal * borrowIndex) / RAY;
        uint256 cash = borrowToken.balanceOf(address(this));
        uint256 reserves = protocolFees;
        uint256 denom = cash + totalBorrows;

        if (denom <= reserves || totalBorrows == 0) return baseRateBps;

        uint256 utilBps = (totalBorrows * 10000) / (denom - reserves);
        if (utilBps <= kinkUtilizationBps) {
            return baseRateBps + (utilBps * slope1Bps) / 10000;
        }

        uint256 excess = utilBps - kinkUtilizationBps;
        return baseRateBps + (kinkUtilizationBps * slope1Bps) / 10000 + (excess * slope2Bps) / 10000;
    }

    function _distributeInterest(uint256 interestAccrued, uint256 ts) private {
        uint256 reserve = (interestAccrued * reserveFactorBps) / 10000;
        uint256 supplierShare = interestAccrued - reserve;
        protocolFees += reserve;

        uint256 totalSupplies = _totalSupplies();
        if (totalSupplies > 0) {
            uint256 deltaIndex = (supplierShare * RAY) / totalSupplies;
            liquidityIndex += deltaIndex;
        } else {
            accruedFees += supplierShare;
        }

        emit InterestAccrued(interestAccrued, reserve, ts);
    }

    function _totalScaledBorrowSupply() internal view returns (uint256) {
        if (address(debtToken) == address(0)) return 0;
        try debtToken.totalScaledSupply() returns (uint256 s) {
            return s;
        } catch {
            return 0;
        }
    }

    function _totalSupplies() internal view returns (uint256) {
        if (address(aToken) == address(0)) return 0;
        try aToken.totalSupply() returns (uint256 s) {
            return s;
        } catch {
            return 0;
        }
    }
}
