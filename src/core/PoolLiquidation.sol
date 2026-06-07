// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "./PoolActions.sol";
import "../libraries/SafeTransferLib.sol";

abstract contract PoolLiquidation is PoolActions {
    function startAuction(address borrower, uint256 duration, uint256 liquidationBonusBps) external nonReentrant {
        _accrueInterest();
        if (isLiquidating[borrower]) revert AccountInLiquidation();
        if (_isHealthy(borrower)) revert PoolHealthy();

        uint256 lot = collateralBalance[borrower];
        if (lot == 0) revert NoCollateral();

        uint256 tab = borrowBalanceOf(borrower);
        uint256 liqDebt = tab;

        uint256 lotToAuction = lot;
        uint256 lotValue = _collateralAmountValueInBorrowToken(lotToAuction);
        uint256 startPrice = lotValue == 0 ? 0 : lotValue - 1;

        collateralBalance[borrower] = 0;
        isLiquidating[borrower] = true;

        if (tab > 0) {
            if (address(debtToken) == address(0)) revert ZeroAddress();
            debtToken.burn(borrower, tab);
        }

        auctions.push(
            Auction({
                borrower: borrower,
                lot: lotToAuction,
                tab: tab,
                liqDebt: liqDebt,
                startPrice: startPrice,
                startTime: block.timestamp,
                duration: duration,
                liquidationBonusBps: liquidationBonusBps,
                active: true
            })
        );

        uint256 auctionId = auctions.length - 1;
        emit AuctionStarted(auctionId, borrower, lotToAuction, tab);
        emit AuctionStartedDetailed(auctionId, borrower, lotToAuction, tab, liqDebt);
    }

    /// @notice current price (in borrow token units) required to buy the lot for auctionId
    function auctionCurrentPrice(uint256 auctionId) public view returns (uint256) {
        if (auctionId >= auctions.length) revert NoAuction();

        Auction storage a = auctions[auctionId];
        if (!a.active) revert AuctionInactive();

        uint256 startPrice = a.startPrice;
        if (startPrice == 0) return 0;

        uint256 elapsed = block.timestamp - a.startTime;
        if (elapsed >= a.duration) {
            return 1;
        }

        uint256 remaining = a.duration - elapsed;
        uint256 price = (startPrice * remaining) / a.duration;
        if (price == 0) price = 1;
        return price;
    }

    /// @notice Bid to settle auction by paying `amount` of `borrowToken` (must be >= current price)
    function bid(uint256 auctionId, uint256 amount) external nonReentrant notInLiquidation {
        _accrueInterest();
        if (auctionId >= auctions.length) revert NoAuction();

        Auction storage a = auctions[auctionId];
        if (!a.active) revert AuctionInactive();

        uint256 price = auctionCurrentPrice(auctionId);
        if (amount < price) revert BidTooLow();

        uint256 protocolFee = _liquidationProtocolFee(a, amount);
        SafeTransferLib.safeTransferFrom(address(borrowToken), msg.sender, address(this), amount + protocolFee);
        SafeTransferLib.safeTransfer(address(collateralToken), msg.sender, a.lot);

        protocolFees += protocolFee;
        if (amount >= a.liqDebt) {
            accruedFees += amount - a.liqDebt;
        } else {
            _socializeBadDebt(a.liqDebt - amount);
        }

        a.active = false;
        isLiquidating[a.borrower] = false;
        emit AuctionSettled(auctionId, msg.sender, amount, a.lot);
    }

    function _liquidationProtocolFee(Auction storage auction, uint256 bidAmount) private view returns (uint256) {
        if (liquidationProtocolFeeBps == 0) return 0;

        uint256 lotValue = _collateralAmountValueInBorrowToken(auction.lot);
        if (lotValue <= bidAmount) return 0;

        uint256 liquidatorProfit = lotValue - bidAmount;
        return (liquidatorProfit * liquidationProtocolFeeBps) / 10000;
    }

    function _collateralAmountValueInBorrowToken(uint256 collateralAmount) private view returns (uint256) {
        if (collateralAmount == 0) return 0;

        uint256 price = _priceTokenAinTokenB(address(collateralToken), address(borrowToken));
        uint8 decColl = collateralToken.decimals();
        uint256 amountScaled = collateralAmount * (10 ** (18 - decColl));
        return (amountScaled * price) / 1e18;
    }

    /// @notice Try to socialize bad debt across all suppliers by reducing `liquidityIndex`.
    /// If suppliers don't exist or loss >= totalSupplies, record as `totalBadDebt` instead.
    function _socializeBadDebt(uint256 loss) internal {
        if (loss == 0) return;

        uint256 totalSupplies = _totalSupplies();
        if (totalSupplies == 0 || loss >= totalSupplies) {
            totalBadDebt += loss;
            emit BadDebtRecorded(loss);
            return;
        }

        uint256 newTotal = totalSupplies - loss;
        liquidityIndex = (liquidityIndex * newTotal) / totalSupplies;
        emit BadDebtRecorded(loss);
    }
}
