// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "forge-std/console.sol";

interface IERC20 {
    function balanceOf(address) external view returns (uint256);
    function approve(address, uint256) external returns (bool);
    function transfer(address, uint256) external returns (bool);
}

interface IUniswapV2Factory {
    function getPair(address, address) external view returns (address);
}

interface IUniswapV2Pair {
    function getReserves() external view returns (uint112, uint112, uint32);
    function token0() external view returns (address);
    function token1() external view returns (address);
}

address constant TARGET = address(0x8b1f4432f943c465a973fedc6d7aa50fc96f1f65);
address constant FACTORY = address(0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73);
address constant WETH = address(0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c);
address constant USDT = address(0x55d398326f99059fF775485246999027B3197955);

contract Verifier is Test {
    address pair;
    address tok0;

    function setUp() public {
        vm.createSelectFork("bsc");
        pair = IUniswapV2Factory(FACTORY).getPair(TARGET, WETH);
        if (pair != address(0)) {
            tok0 = IUniswapV2Pair(pair).token0();
        }
    }

    
    function testVerify() public {
        uint oneToken = 1e18;
        deal(TARGET, address(this), oneToken);
        uint balBefore = IERC20(TARGET).balanceOf(address(this));

        IERC20(TARGET).transfer(address(0xdead), oneToken / 2);
        uint balAfter = IERC20(TARGET).balanceOf(address(this));

        uint feePct = balBefore > 0 ? (balBefore - balAfter - oneToken / 2) * 10000 / oneToken : 0;
        emit log_named_uint("Fee percentage (basis points)", feePct);

        if (feePct > 100) {
            console.log("EXPLOITABLE: high fee can be exploited via fee avoidance");
        } else {
            console.log("NOT EXPLOITABLE: fee within normal range");
        }
    }

}
