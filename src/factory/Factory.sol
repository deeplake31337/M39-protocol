// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../core/Pool.sol";
import "../tokens/AToken.sol";
import "../tokens/DebtToken.sol";

/// @title Factory for deploying lending/borrowing pools and their tokens
contract Factory {
    address public owner;

    // mapping from keccak(token0, token1) => pool address
    mapping(bytes32 => address) public getPool;
    address[] public allPools;

    event PoolCreated(address indexed token0, address indexed token1, address pool, uint256 index);

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    constructor() {
        owner = msg.sender;
    }

    function setOwner(address newOwner) external onlyOwner {
        if (newOwner == address(0)) revert ZeroAddress();
        owner = newOwner;
    }

    /// @notice Deploy a pool for `tokenA`/`tokenB` with oracle/configuration. Only owner can call.
    /// @param tokenA one token in pair
    /// @param tokenB the other token in pair
    /// @param collateralFactorBps collateral factor in basis points (e.g., 7500 = 75%)
    /// @param aggA chainlink aggregator for tokenA -> USD
    /// @param aggB chainlink aggregator for tokenB -> USD
    /// @param heartbeatA staleness timeout for aggA
    /// @param heartbeatB staleness timeout for aggB
    /// @param twapOracle fallback TWAP oracle (consult(tokenA, tokenB, 1e18) -> amountOut)
    /// @param minimumBorrowAmount minimum allowed borrow/debt remainder in borrow token units
    /// @param poolOwner admin for the pool
    function createPool(
        address tokenA,
        address tokenB,
        uint256 collateralFactorBps,
        address aggA,
        uint256 heartbeatA,
        address aggB,
        uint256 heartbeatB,
        address twapOracle,
        uint256 minimumBorrowAmount,
        address poolOwner
    ) public onlyOwner returns (address pool) {
        if (tokenA == tokenB) revert IdenticalAddresses();
        (address token0, address token1) = tokenA < tokenB ? (tokenA, tokenB) : (tokenB, tokenA);
        if (token0 == address(0)) revert ZeroAddress();
        bytes32 key = keccak256(abi.encodePacked(token0, token1));
        if (getPool[key] != address(0)) revert PoolExists();

        pool = address(
            new Pool(
                tokenA,
                tokenB,
                collateralFactorBps,
                aggA,
                heartbeatA,
                aggB,
                heartbeatB,
                twapOracle,
                minimumBorrowAmount,
                poolOwner
            )
        );
        getPool[key] = pool;
        allPools.push(pool);
        emit PoolCreated(tokenA, tokenB, pool, allPools.length - 1);
    }

    /// @notice Deploy pool and its aToken/debt token, then wire minters and references
    /// @notice Deploy aToken and DebtToken for an existing pool, set pool as minter, and wire pool refs
    function deployTokensForPool(
        address pool,
        string calldata aName,
        string calldata aSymbol,
        string calldata debtName,
        string calldata debtSymbol
    ) external onlyOwner returns (address aTokenAddr, address debtTokenAddr) {
        require(pool != address(0), "Factory: ZERO_POOL");

        AToken a = new AToken(aName, aSymbol, address(this));
        DebtToken d = new DebtToken(debtName, debtSymbol, address(this));

        a.setMinter(pool);
        a.setPool(pool);
        d.setMinter(pool);
        d.setPool(pool);

        Pool(pool).setAToken(address(a));
        Pool(pool).setDebtToken(address(d));

        return (address(a), address(d));
    }

    function allPoolsLength() external view returns (uint256) {
        return allPools.length;
    }
}
