// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "../interfaces/Types.sol";
import "../tokens/AToken.sol";
import "../tokens/DebtToken.sol";
import "../libraries/ReentrancyGuard.sol";
import "../libraries/Errors.sol";

abstract contract PoolState is ReentrancyGuard {
    address public factory;
    address public owner;

    IERC20Metadata public borrowToken;
    IERC20Metadata public collateralToken;

    AggregatorV3Interface public aggBorrow;
    AggregatorV3Interface public aggCollateral;
    uint256 public heartbeatBorrow;
    uint256 public heartbeatCollateral;
    IUniswapTwap public twapOracle;

    uint256 public collateralFactorBps;
    mapping(address => uint256) public collateralBalance;
    mapping(address => bool) public isLiquidating;

    uint256 public accruedFees;
    uint256 public totalBadDebt;

    uint256 public borrowIndex;
    uint256 public liquidityIndex;
    uint256 public lastAccrualTimestamp;
    uint256 public annualBorrowRateBps;
    uint256 public baseRateBps;
    uint256 public slope1Bps;
    uint256 public slope2Bps;
    uint256 public kinkUtilizationBps;
    uint256 public reserveFactorBps;
    uint256 public protocolFees;

    uint256 internal constant RAY = 1e27;
    uint256 internal constant SECONDS_PER_YEAR = 31536000;

    uint256 public borrowFeeBps;
    uint256 public closeFactorBps;
    uint256 public minimumBorrowAmount;
    uint256 public maxSupplyAmount;
    uint256 public liquidationProtocolFeeBps;
    AToken public aToken;
    DebtToken public debtToken;

    struct Auction {
        address borrower;
        uint256 lot;
        uint256 tab;
        uint256 liqDebt;
        uint256 startPrice;
        uint256 startTime;
        uint256 duration;
        uint256 liquidationBonusBps;
        bool active;
    }

    Auction[] public auctions;

    event CollateralDeposited(address indexed user, uint256 amount);
    event Borrowed(address indexed user, uint256 amount);
    event Repaid(address indexed user, uint256 amount);
    event CollateralWithdrawn(address indexed user, uint256 amount);
    event AuctionStarted(uint256 indexed auctionId, address indexed borrower, uint256 lot, uint256 tab);
    event AuctionStartedDetailed(
        uint256 indexed auctionId, address indexed borrower, uint256 lot, uint256 tab, uint256 liqDebt
    );
    event AuctionSettled(uint256 indexed auctionId, address indexed winner, uint256 paid, uint256 received);
    event SupplyDeposited(address indexed user, uint256 amount);
    event SupplyWithdrawn(address indexed user, uint256 amount, uint256 yield);
    event BadDebtRecorded(uint256 amount);
    event InterestAccrued(uint256 interest, uint256 reserve, uint256 timestamp);

    modifier onlyOwner() {
        if (msg.sender != owner) revert Unauthorized();
        _;
    }

    modifier notInLiquidation() {
        if (isLiquidating[msg.sender]) revert AccountInLiquidation();
        _;
    }

    function auctionsLength() external view returns (uint256) {
        return auctions.length;
    }
}
