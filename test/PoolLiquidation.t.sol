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

contract PoolLiquidationTest is Test {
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
        pool = new Pool(
            address(borrow),
            address(collateral),
            5000,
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

        // fund pool so it can lend
        borrow.transfer(address(pool), 1e22);
        // fund borrower and bidder
        borrow.transfer(borrower, 1e21);
        collateral.transfer(borrower, 1e21);
        borrow.transfer(bidder, 1e21);
    }

    function _dropCollateralPrice(uint256 newPrice) internal {
        vm.store(address(cColl), bytes32(uint256(0)), bytes32(newPrice));
    }

    function _startUnsafeAuction() internal returns (uint256 auctionId) {
        vm.prank(borrower);
        collateral.approve(address(pool), 1e20);
        vm.prank(borrower);
        pool.depositCollateral(1e20);

        pool.setBorrowFee(0);
        vm.prank(borrower);
        pool.borrow(5e19);

        _dropCollateralPrice(6e17);
        pool.startAuction(borrower, 3600, 1000);
        return 0;
    }

    function testAuctionStartsOnPriceDropAndBidSettles() public {
        // borrower deposits collateral and borrows
        vm.prank(borrower);
        collateral.approve(address(pool), 1e20);
        vm.prank(borrower);
        pool.depositCollateral(1e20);

        // set borrower allowance
        vm.prank(borrower);
        borrow.approve(address(pool), 1e20);

        // set borrow fee as pool owner and borrower borrows
        pool.setBorrowFee(0);
        pool.setRateModel(1000, 0, 0, 8000);
        pool.setLiquidationProtocolFee(1000);
        vm.prank(borrower);
        pool.borrow(5e19); // large borrow relative to collateral

        // now simulate price drop of collateral by lowering chainlink answer for collateral
        // write to storage slot 0 of ChainlinkMock to set answer to 0.6e18
        bytes32 slot = bytes32(uint256(0));
        bytes32 newVal = bytes32(uint256(6e17));
        vm.store(address(cColl), slot, newVal);

        // start auction (should succeed after price drop)
        pool.startAuction(borrower, 3600, 1000);
        // read first auction (fresh pool)
        (, uint256 lot,, uint256 liqDebt, uint256 startPrice,,,, bool active) = pool.auctions(0);
        assertTrue(active);
        assertEq(lot, 1e20);
        assertEq(liqDebt, 5e19);
        uint256 auctionId = 0;
        uint256 price = pool.auctionCurrentPrice(auctionId);
        uint256 lotValue = (lot * 6e17) / 1e18;
        uint256 expectedStartPrice = lotValue - 1;
        assertEq(startPrice, expectedStartPrice);
        assertEq(price, expectedStartPrice);
        assertGt(lotValue, price);
        assertTrue(pool.isLiquidating(borrower));
        assertEq(pool.borrowBalanceOf(borrower), 0);

        vm.warp(block.timestamp + 1200);
        pool.setReserveFactor(pool.reserveFactorBps());
        assertEq(pool.borrowBalanceOf(borrower), 0);
        price = pool.auctionCurrentPrice(auctionId);
        assertLt(price, liqDebt);

        vm.prank(borrower);
        vm.expectRevert(AccountInLiquidation.selector);
        pool.repay(1);

        uint256 bidAmount = liqDebt;
        uint256 expectedProtocolFee = ((lotValue - bidAmount) * 1000) / 10000;

        // bidder pays debt amount plus protocol fee to win
        vm.prank(bidder);
        borrow.approve(address(pool), bidAmount + expectedProtocolFee);
        vm.prank(bidder);
        pool.bid(auctionId, bidAmount);

        // after settlement, borrower is unlocked and full position is closed
        uint256 collBal = pool.collateralBalance(borrower);
        assertEq(collBal, 0);
        assertFalse(pool.isLiquidating(borrower));
        assertEq(pool.borrowBalanceOf(borrower), 0);
        assertEq(pool.protocolFees(), expectedProtocolFee);
    }

    function testCannotStartAuctionForHealthyBorrower() public {
        vm.prank(borrower);
        collateral.approve(address(pool), 1e20);
        vm.prank(borrower);
        pool.depositCollateral(1e20);

        vm.expectRevert(PoolHealthy.selector);
        pool.startAuction(borrower, 3600, 1000);
    }

    function testCannotStartSecondAuctionWhileBorrowerIsLiquidating() public {
        _startUnsafeAuction();

        vm.expectRevert(AccountInLiquidation.selector);
        pool.startAuction(borrower, 3600, 1000);
    }

    function testBidBelowCurrentPriceReverts() public {
        uint256 auctionId = _startUnsafeAuction();
        uint256 price = pool.auctionCurrentPrice(auctionId);

        vm.prank(bidder);
        borrow.approve(address(pool), price - 1);
        vm.prank(bidder);
        vm.expectRevert(BidTooLow.selector);
        pool.bid(auctionId, price - 1);
    }

    function testAuctionPriceDecaysToOneAfterDuration() public {
        uint256 auctionId = _startUnsafeAuction();

        vm.warp(block.timestamp + 3600);
        assertEq(pool.auctionCurrentPrice(auctionId), 1);
    }

    function testSettledAuctionCannotBeBidAgain() public {
        uint256 auctionId = _startUnsafeAuction();
        uint256 amount = pool.auctionCurrentPrice(auctionId);
        uint256 protocolFee = ((6e19 - amount) * pool.liquidationProtocolFeeBps()) / 10000;

        vm.prank(bidder);
        borrow.approve(address(pool), amount + protocolFee);
        vm.prank(bidder);
        pool.bid(auctionId, amount);

        vm.prank(bidder);
        vm.expectRevert(AuctionInactive.selector);
        pool.bid(auctionId, amount);
    }
}
