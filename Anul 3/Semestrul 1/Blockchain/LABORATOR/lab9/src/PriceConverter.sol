// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AggregatorV3Interface} from "@chainlink/contracts/src/v0.8/shared/interfaces/AggregatorV3Interface.sol";

/// @notice Conversii intre USD si wei pe baza feed-ului Chainlink ETH/USD
/// @dev Valorile USD folosesc 18 zecimale, de exemplu 10 USD = 10e18
library PriceConverter {
    error InvalidPrice(int256 answer);
    error StalePrice(uint256 updatedAt, uint256 currentTime);
    error FuturePrice(uint256 updatedAt, uint256 currentTime);
    error UnsupportedFeedDecimals(uint8 decimals);

    /// @return pretul unui ETH in USD, scalat la 18 zecimale
    function getPrice(AggregatorV3Interface feed, uint256 maxDelay) internal view returns (uint256) {
        (, int256 answer,, uint256 updatedAt,) = feed.latestRoundData();
        if (answer <= 0) revert InvalidPrice(answer);
        //1.4 Verifica timestamp-urile viitoare inainte de scadere, pentru a evita underflow-ul
        if (updatedAt > block.timestamp) revert FuturePrice(updatedAt, block.timestamp);
        if (updatedAt == 0 || block.timestamp - updatedAt > maxDelay) {
            revert StalePrice(updatedAt, block.timestamp);
        }
        uint8 feedDecimals = feed.decimals();
        //1.3 Normalizeaza feed-urile la formatul USD cu 18 zecimale
        if (feedDecimals > 77) revert UnsupportedFeedDecimals(feedDecimals);
        if (feedDecimals < 18) {
            return uint256(answer) * 10 ** uint256(18 - feedDecimals);
        }
        if (feedDecimals > 18) {
            uint256 normalizedPrice = uint256(answer) / 10 ** uint256(feedDecimals - 18);
            if (normalizedPrice == 0) revert InvalidPrice(answer);
            return normalizedPrice;
        }
        return uint256(answer);
    }

    /// @return valoarea in wei pentru usdAmount, rotunjita in sus
    function usdToWei(AggregatorV3Interface feed, uint256 maxDelay, uint256 usdAmount)
        internal
        view
        returns (uint256)
    {
        uint256 price = getPrice(feed, maxDelay);
        return (usdAmount * 1e18 + price - 1) / price;
    }

    /// @return valoarea in USD cu 18 zecimale pentru weiAmount, rotunjita in jos
    function weiToUsd(AggregatorV3Interface feed, uint256 maxDelay, uint256 weiAmount)
        internal
        view
        returns (uint256)
    {
        return (weiAmount * getPrice(feed, maxDelay)) / 1e18;
    }
}
