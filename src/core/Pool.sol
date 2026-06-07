// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "./PoolAdmin.sol";

contract Pool is PoolAdmin {
    constructor(
        address _borrowToken,
        address _collateralToken,
        uint256 _collateralFactorBps,
        address _aggBorrow,
        uint256 _heartbeatBorrow,
        address _aggCollateral,
        uint256 _heartbeatCollateral,
        address _twapOracle,
        uint256 _minimumBorrowAmount,
        address _owner
    ) {
        if (_borrowToken == _collateralToken) revert IdenticalAddresses();
        if (_borrowToken == address(0) || _collateralToken == address(0)) revert ZeroAddress();
        if (_owner == address(0)) revert ZeroAddress();

        factory = msg.sender;
        owner = _owner;

        borrowToken = IERC20Metadata(_borrowToken);
        collateralToken = IERC20Metadata(_collateralToken);
        collateralFactorBps = _collateralFactorBps;

        aggBorrow = AggregatorV3Interface(_aggBorrow);
        heartbeatBorrow = _heartbeatBorrow;
        aggCollateral = AggregatorV3Interface(_aggCollateral);
        heartbeatCollateral = _heartbeatCollateral;
        twapOracle = IUniswapTwap(_twapOracle);
        minimumBorrowAmount = _minimumBorrowAmount;

        closeFactorBps = 5000;
        borrowIndex = RAY;
        liquidityIndex = RAY;
        lastAccrualTimestamp = block.timestamp;
    }
}
