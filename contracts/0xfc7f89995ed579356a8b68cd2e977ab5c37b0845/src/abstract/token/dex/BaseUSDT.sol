// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {IUniswapV2Factory} from "@uniswap-v2-core-1.0.1/contracts/interfaces/IUniswapV2Factory.sol";
import {IERC20} from "@openzeppelin-contracts-5.0.2/token/ERC20/IERC20.sol";
import {_USDT, _FACTORY} from "../constant.sol";

contract Distributor {
    constructor() {
        IERC20(_USDT).approve(msg.sender, type(uint256).max);
    }
}

abstract contract BaseUSDT {
    address public immutable uniswapV2Pair;
    address public immutable distributor;

    constructor() {
        require(_USDT < address(this), "vd");
        uniswapV2Pair = IUniswapV2Factory(_FACTORY).createPair(address(this), _USDT);
        distributor = address(new Distributor());
    }
}
