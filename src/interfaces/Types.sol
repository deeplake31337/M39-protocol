// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface IERC20 {
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function transfer(address recipient, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
}

interface IERC20Metadata is IERC20 {
    function decimals() external view returns (uint8);
}

interface AggregatorV3Interface {
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
    function decimals() external view returns (uint8);
}

/// @notice Minimal interface for a TWAP oracle that can give price between two tokens
interface IUniswapTwap {
    /// @notice Return amountOut for amountIn of tokenIn -> tokenOut
    function consult(address tokenIn, address tokenOut, uint256 amountIn) external view returns (uint256 amountOut);
    // Minimal subset of Uniswap V3 pool interface used for observe-based TWAP
    function observe(uint32[] calldata secondsAgos)
        external
        view
        returns (int56[] memory tickCumulatives, uint160[] memory secondsPerLiquidityCumulativeX128);
    function token0() external view returns (address);
    function token1() external view returns (address);
}
