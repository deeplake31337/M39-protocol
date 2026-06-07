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

contract PoolTest is Test {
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
        // deploy pool directly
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
        pool.setAToken(address(aToken));
        pool.setDebtToken(address(dToken));

        // fund test actor
        borrow.transfer(address(this), 0);
    }

    function testDepositBorrowAccrueRepay() public {
        // deposit supply
        borrow.approve(address(pool), 1e20);
        pool.depositSupply(1e20);

        // deposit collateral
        collateral.approve(address(pool), 1e20);
        pool.depositCollateral(1e20);

        // borrow small amount
        pool.setBorrowFee(50);
        pool.setRateModel(200, 400, 2000, 8000);
        pool.setReserveFactor(1000);
        pool.borrow(1e18);

        // warp time and trigger accrue via external call
        vm.warp(block.timestamp + 3600);
        pool.setReserveFactor(pool.reserveFactorBps());

        uint256 owed = pool.borrowBalanceOf(address(this));
        assertGt(owed, 1e18);
        assertGt(pool.protocolFees(), 0);

        // repay only principal (debt token only covers principal in this simplified test)
        borrow.approve(address(pool), 1e18);
        pool.repay(1e18);
        uint256 remaining = pool.borrowBalanceOf(address(this));
        assertGt(remaining, 0);
    }

    function testBorrowMinimumAndRepayRemainderMinimum() public {
        Pool minPool = new Pool(
            address(borrow),
            address(collateral),
            7500,
            address(new ChainlinkMock(1e18, 18)),
            86400,
            address(new ChainlinkMock(1e18, 18)),
            86400,
            address(0),
            1e18,
            address(this)
        );

        AToken minAToken = new AToken("aMin", "aMIN", address(this));
        DebtToken minDebtToken = new DebtToken("dMin", "dMIN", address(this));
        minAToken.setMinter(address(minPool));
        minAToken.setPool(address(minPool));
        minDebtToken.setMinter(address(minPool));
        minPool.setAToken(address(minAToken));
        minPool.setDebtToken(address(minDebtToken));

        borrow.approve(address(minPool), 1e21);
        minPool.depositSupply(1e21);
        collateral.approve(address(minPool), 1e21);
        minPool.depositCollateral(1e21);

        vm.expectRevert(BorrowBelowMinimum.selector);
        minPool.borrow(0.5e18);

        minPool.borrow(2e18);

        borrow.approve(address(minPool), 2e18);
        vm.expectRevert(RemainingDebtBelowMinimum.selector);
        minPool.repay(1.5e18);

        minPool.repay(2e18);
        assertEq(minPool.borrowBalanceOf(address(this)), 0);
    }

    function testMaxSupplyAmountCapsDeposits() public {
        pool.setMaxSupplyAmount(2e18);

        borrow.approve(address(pool), 3e18);
        pool.depositSupply(1e18);
        pool.depositSupply(1e18);

        vm.expectRevert(SupplyCapExceeded.selector);
        pool.depositSupply(1);
    }

    function testWithdrawCollateralCannotMakePositionUnhealthy() public {
        borrow.approve(address(pool), 1e20);
        pool.depositSupply(1e20);

        collateral.approve(address(pool), 1e20);
        pool.depositCollateral(1e20);

        pool.setBorrowFee(0);
        pool.borrow(5e19);

        vm.expectRevert(UnderCollateralized.selector);
        pool.withdrawCollateral(5e19);

        assertEq(pool.collateralBalance(address(this)), 1e20);
        assertEq(pool.borrowBalanceOf(address(this)), 5e19);
    }

    function testOwnerOnlyAdminSettersAndBpsValidation() public {
        vm.prank(address(0xBAD));
        vm.expectRevert(Unauthorized.selector);
        pool.setMaxSupplyAmount(10e18);

        vm.expectRevert(InvalidBps.selector);
        pool.setBorrowFee(10001);

        vm.expectRevert(InvalidBps.selector);
        pool.setReserveFactor(10001);

        vm.expectRevert(InvalidBps.selector);
        pool.setLiquidationProtocolFee(10001);
    }

    // note: liquidation flow depends on oracle behavior; separate tests can simulate off-chain price moves
}
