// SPDX-License-Identifier: MIT
pragma solidity >=0.8.31 <0.10.0;

import "../derivatives/Futures.sol";

contract FuturesWrapper {

    function futurePrice(uint128 spot, uint32 timeToExp, uint64 rate) external pure returns (uint256) {
        return Futures.futurePrice(spot, timeToExp, rate);
    }

    function futurePriceMG(
        uint128 spot,
        uint32 timeToExp,
        uint64 rate
    ) external view returns (uint256) {
        uint256 result;
        uint256 startGas;
        uint256 endGas;
        startGas = gasleft();

        result = Futures.futurePrice(spot, timeToExp, rate);

        endGas = gasleft();
        
        return startGas - endGas;
    }
}
