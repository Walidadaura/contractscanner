// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {BaseUSDT, USDT} from "./BaseUSDT.sol";
import {IUniswapV2Pair} from "@uniswap/v2-core/contracts/interfaces/IUniswapV2Pair.sol";

abstract contract BaseUSDTWA is BaseUSDT {
    constructor() {
        // 移除USDT地址检查，因为在部署时无法确定当前合约地址
        // require(USDT < address(this), "vd");
    }

    uint256 internal constant LIQ_CHECK_BPS = 10; // 0.1%
    uint256 internal constant MIN_TH_USDT = 1e18; // BSC USDT=18 decimals 时=1 USDT
    uint256 internal constant MIN_TH_TOKEN = 1e18; // 1 Token（按你 token 18 decimals）

    function _th(address token, uint112 r) private pure returns (uint256 t) {
        t = (uint256(r) * LIQ_CHECK_BPS) / 10000;

        uint256 minT = (token == USDT) ? MIN_TH_USDT : MIN_TH_TOKEN;
        if (t < minT) t = minT;
    }

    function _isAddLiquidity() internal view returns (bool) {
        IUniswapV2Pair pair = IUniswapV2Pair(uniswapV2Pair);
        address t0 = pair.token0();
        address t1 = pair.token1();
        (uint112 r0, uint112 r1,) = pair.getReserves();

        uint256 b0 = IERC20(t0).balanceOf(address(pair));
        uint256 b1 = IERC20(t1).balanceOf(address(pair));

        return (b0 > uint256(r0) + _th(t0, r0)) && (b1 > uint256(r1) + _th(t1, r1));
    }

    function _isRemoveLiquidity() internal view returns (bool) {
        IUniswapV2Pair pair = IUniswapV2Pair(uniswapV2Pair);
        address t0 = pair.token0();
        address t1 = pair.token1();
        (uint112 r0, uint112 r1,) = pair.getReserves();

        uint256 b0 = IERC20(t0).balanceOf(address(pair));
        uint256 b1 = IERC20(t1).balanceOf(address(pair));

        return (b0 + _th(t0, r0) < uint256(r0)) && (b1 + _th(t1, r1) < uint256(r1));
    }
}
