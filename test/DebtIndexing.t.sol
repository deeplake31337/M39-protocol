// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Test.sol";
import "../src/core/Pool.sol";
import "../src/tokens/AToken.sol";
import "../src/tokens/DebtToken.sol";

contract ERC20Mock {
    string public name = "Mock";
    string public symbol = "MCK";
    uint8 public decimals = 18;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    constructor(uint256 initial) {
        balanceOf[msg.sender] = initial;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount);
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        if (msg.sender != from) {
            require(allowance[from][msg.sender] >= amount);
            allowance[from][msg.sender] -= amount;
        }
        require(balanceOf[from] >= amount);
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }
}

contract ChainlinkMock {
    int256 public answer;
    uint8 public dec;

    constructor(int256 _answer, uint8 _dec) {
        answer = _answer;
        dec = _dec;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        return (0, answer, 0, block.timestamp, 0);
    }

    function decimals() external view returns (uint8) {
        return dec;
    }
}

contract DebtIndexingTest is Test {
    Pool pool;
    AToken aToken;
    DebtToken dToken;
    ERC20Mock borrow;
    ERC20Mock collateral;

    function setUp() public {
        borrow = new ERC20Mock(1e24);
        collateral = new ERC20Mock(1e24);
        ChainlinkMock cBorrow = new ChainlinkMock(1e18, 18);
        ChainlinkMock cColl = new ChainlinkMock(1e18, 18);
        pool = new Pool(
            address(borrow),
            address(collateral),
            7500,
            address(cBorrow),
            86400,
            address(cColl),
            86400,
            address(0),
            0,
            address(this)
        );
        aToken = new AToken("aMock", "aM", address(this));
        dToken = new DebtToken("dMock", "dM", address(this));
        aToken.setMinter(address(pool));
        aToken.setPool(address(pool));
        dToken.setMinter(address(pool));
        dToken.setPool(address(pool));
        pool.setAToken(address(aToken));
        pool.setDebtToken(address(dToken));
        borrow.transfer(address(this), 0);
    }

    function testDebtBalanceGrowsWithIndex() public {
        borrow.approve(address(pool), 1e20);
        pool.depositSupply(1e20);
        collateral.approve(address(pool), 1e20);
        pool.depositCollateral(1e20);

        pool.setBorrowFee(0);
        pool.setRateModel(200, 400, 2000, 8000);
        pool.borrow(1e18);

        uint256 beforeBal = dToken.balanceOf(address(this));
        assertEq(beforeBal, 1e18);

        vm.warp(block.timestamp + 3600);
        // trigger accrue
        pool.setReserveFactor(pool.reserveFactorBps());

        uint256 afterBal = dToken.balanceOf(address(this));
        assertGt(afterBal, beforeBal, "Debt token balance should increase after accrual");
    }
}
