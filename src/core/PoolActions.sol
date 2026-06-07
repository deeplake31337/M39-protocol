// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "./PoolInterest.sol";
import "../libraries/SafeTransferLib.sol";

abstract contract PoolActions is PoolInterest {
    function depositCollateral(uint256 amount) external notInLiquidation {
        if (amount == 0) revert InsufficientBalance();
        SafeTransferLib.safeTransferFrom(address(collateralToken), msg.sender, address(this), amount);
        collateralBalance[msg.sender] += amount;
        emit CollateralDeposited(msg.sender, amount);
    }

    function withdrawCollateral(uint256 amount) external notInLiquidation {
        if (amount == 0) revert InsufficientBalance();
        if (collateralBalance[msg.sender] < amount) revert InsufficientBalance();

        collateralBalance[msg.sender] -= amount;
        if (!_isHealthy(msg.sender)) revert UnderCollateralized();

        SafeTransferLib.safeTransfer(address(collateralToken), msg.sender, amount);
        emit CollateralWithdrawn(msg.sender, amount);
    }

    /// @notice Lenders deposit `borrowToken` to earn yield from borrow fees
    function depositSupply(uint256 amount) external nonReentrant notInLiquidation {
        _accrueInterest();
        if (amount == 0) revert InsufficientBalance();
        if (address(aToken) == address(0)) revert ZeroAddress();

        uint256 supplyAfterDeposit = _totalSupplies() + amount;
        if (maxSupplyAmount > 0 && supplyAfterDeposit > maxSupplyAmount) revert SupplyCapExceeded();

        SafeTransferLib.safeTransferFrom(address(borrowToken), msg.sender, address(this), amount);
        aToken.mint(msg.sender, amount);
        emit SupplyDeposited(msg.sender, amount);
    }

    function borrow(uint256 amount) external nonReentrant notInLiquidation {
        _accrueInterest();
        if (amount == 0) revert InsufficientBalance();
        if (amount < minimumBorrowAmount) revert BorrowBelowMinimum();

        uint256 fee = (amount * borrowFeeBps) / 10000;
        uint256 out = amount - fee;
        uint256 collValue = _collateralValueInBorrowToken(msg.sender);
        uint256 newDebt = borrowBalanceOf(msg.sender) + amount;
        if (newDebt * 10000 > collValue * collateralFactorBps) revert UnderCollateralized();

        accruedFees += fee;
        SafeTransferLib.safeTransfer(address(borrowToken), msg.sender, out);

        if (address(debtToken) == address(0)) revert ZeroAddress();
        debtToken.mint(msg.sender, amount);
        emit Borrowed(msg.sender, amount);
    }

    function repay(uint256 amount) external nonReentrant notInLiquidation {
        _accrueInterest();
        if (amount == 0) revert InsufficientBalance();

        uint256 userDebt = borrowBalanceOf(msg.sender);
        uint256 repayAmount = amount;
        if (amount >= userDebt) {
            repayAmount = userDebt;
        }

        uint256 remainingDebt = userDebt - repayAmount;
        if (remainingDebt > 0 && remainingDebt < minimumBorrowAmount) revert RemainingDebtBelowMinimum();

        SafeTransferLib.safeTransferFrom(address(borrowToken), msg.sender, address(this), repayAmount);

        if (address(debtToken) == address(0)) revert ZeroAddress();
        debtToken.burn(msg.sender, repayAmount);
        emit Repaid(msg.sender, repayAmount);
    }

    /// @notice Withdraw supply (principal + pro-rata yield)
    function withdrawSupply(uint256 amount) external notInLiquidation {
        _accrueInterest();
        if (amount == 0) revert InsufficientBalance();
        if (address(aToken) == address(0)) revert ZeroAddress();

        aToken.burn(msg.sender, amount);
        SafeTransferLib.safeTransfer(address(borrowToken), msg.sender, amount);
        emit SupplyWithdrawn(msg.sender, amount, 0);
    }
}
