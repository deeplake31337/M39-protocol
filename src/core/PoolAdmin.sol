// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "./PoolLiquidation.sol";
import "../libraries/SafeTransferLib.sol";

abstract contract PoolAdmin is PoolLiquidation {
    /// @notice Set the aToken contract (owner must set to enable mint/burn)
    function setAToken(address _aToken) external onlyOwner {
        if (_aToken == address(0)) revert ZeroAddress();
        aToken = AToken(_aToken);
    }

    /// @notice Set the debt token contract
    function setDebtToken(address _debtToken) external onlyOwner {
        if (_debtToken == address(0)) revert ZeroAddress();
        debtToken = DebtToken(_debtToken);
        try DebtToken(_debtToken).setPool(address(this)) {} catch {}
    }

    function setCollateralFactor(uint256 bps) external onlyOwner {
        if (bps > 10000) revert InvalidBps();
        collateralFactorBps = bps;
    }

    function setAnnualBorrowRate(uint256 bps) external onlyOwner {
        if (bps > 1000000) revert InvalidBps();
        _accrueInterest();
        annualBorrowRateBps = bps;
    }

    function setCloseFactor(uint256 bps) external onlyOwner {
        if (bps > 10000) revert InvalidBps();
        closeFactorBps = bps;
    }

    function setReserveFactor(uint256 bps) external onlyOwner {
        if (bps > 10000) revert InvalidBps();
        _accrueInterest();
        reserveFactorBps = bps;
    }

    function setRateModel(uint256 _baseRateBps, uint256 _slope1Bps, uint256 _slope2Bps, uint256 _kinkUtilBps)
        external
        onlyOwner
    {
        baseRateBps = _baseRateBps;
        slope1Bps = _slope1Bps;
        slope2Bps = _slope2Bps;
        kinkUtilizationBps = _kinkUtilBps;
    }

    function collectProtocolFees(address to) external onlyOwner {
        if (protocolFees == 0) revert InsufficientBalance();
        uint256 amt = protocolFees;
        protocolFees = 0;
        SafeTransferLib.safeTransfer(address(borrowToken), to, amt);
    }

    function setOwner(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        owner = newOwner;
    }

    function setBorrowFee(uint256 bps) external onlyOwner {
        if (bps > 10000) revert InvalidBps();
        borrowFeeBps = bps;
    }

    function setLiquidationProtocolFee(uint256 bps) external onlyOwner {
        if (bps > 10000) revert InvalidBps();
        liquidationProtocolFeeBps = bps;
    }

    function setMaxSupplyAmount(uint256 amount) external onlyOwner {
        maxSupplyAmount = amount;
    }
}
