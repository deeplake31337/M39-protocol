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

contract PoolSocializeTest is Test {
    Pool pool;
    AToken aToken;
    DebtToken dToken;
    ERC20Mock borrow;
    ERC20Mock collateral;
    ChainlinkMock cBorrow;
    ChainlinkMock cColl;

    address borrower = address(0xBEEF);
    address bidder = address(0xCAFE);

    function setUp() public {
        borrow = new ERC20Mock(1e24);
        collateral = new ERC20Mock(1e24);
        cBorrow = new ChainlinkMock(1e18, 18);
        cColl = new ChainlinkMock(1e18, 18);

        // use high collateralFactor so borrower can take big loan
        pool = new Pool(
            address(borrow),
            address(collateral),
            10000,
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

        // fund borrower and bidder
        borrow.transfer(borrower, 1e22);
        collateral.transfer(borrower, 2e22);
        borrow.transfer(bidder, 1e21);
    }

    function testSocializeBadDebtToSupplier() public {
        // supplier deposits large supply
        borrow.approve(address(pool), 1e21);
        pool.depositSupply(1e21);

        uint256 beforeSupplier = aToken.balanceOf(address(this));
        assertEq(beforeSupplier, 1e21);

        // borrower deposits collateral and borrows large amount
        vm.prank(borrower);
        collateral.approve(address(pool), 2e21);
        vm.prank(borrower);
        pool.depositCollateral(2e21);

        vm.prank(borrower);
        borrow.approve(address(pool), 1e21);
        vm.prank(borrower);
        pool.borrow(1e21); // full liquidation means liqDebt = tab = 1e21

        // simulate collateral price drop so borrower becomes undercollateralized,
        // while still leaving enough collateral for the auction bonus.
        bytes32 slot = bytes32(uint256(0));
        bytes32 newVal = bytes32(uint256(4e17));
        vm.store(address(cColl), slot, newVal);

        // start auction with tiny duration, then warp so price decays to 1
        pool.startAuction(borrower, 1, 1000);
        vm.warp(block.timestamp + 2);

        uint256 price = pool.auctionCurrentPrice(0);
        assertEq(price, 1);

        // bidder pays floor price to win
        vm.prank(bidder);
        borrow.approve(address(pool), price);
        vm.prank(bidder);
        pool.bid(0, price);

        // after socialize, supplier's aToken balance should be reduced by loss (liqDebt - 1)
        uint256 afterSupplier = aToken.balanceOf(address(this));
        uint256 expected = beforeSupplier - 1e21 + 1;
        assertEq(afterSupplier, expected);

        // totalBadDebt should be zero because we socialized
        assertEq(pool.totalBadDebt(), 0);
    }
}
