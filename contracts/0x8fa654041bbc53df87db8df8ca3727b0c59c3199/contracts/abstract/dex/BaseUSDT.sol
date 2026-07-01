// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {IUniswapV2Factory} from "@uniswap/v2-core/contracts/interfaces/IUniswapV2Factory.sol";
import {IUniswapV2Router02} from "@uniswap/v2-periphery/contracts/interfaces/IUniswapV2Router02.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {_USDT, _ROUTER} from "../../Const.sol";

address constant PinkLock02 = 0x407993575c91ce7643a4d4cCACc9A98c36eE1BBE;
address constant USDT = _USDT;

/**
 * @title BaseUSDT
 * @author SO Simulation Team
 * @notice 基于 USDT 交易对的抽象基础合约
 * @dev 提供与 Uniswap V2 交互的基础功能：
 *      - 创建 USDT 交易对
 *      - 交换和流动性管理
 *      - 重入保护
 * 
 * @custom:security 使用 lockTheSwap 修饰符防止重入攻击
 */
abstract contract BaseUSDT {
    /// @notice 标记是否处于交换或添加流动性过程中，防止重入攻击
    bool public inSwapAndLiquify;
    /// @notice Uniswap V2 Router 合约实例
    IUniswapV2Router02 constant uniswapV2Router = IUniswapV2Router02(_ROUTER);
    /// @notice USDT 交易对地址（不可变）
    address public immutable uniswapV2Pair;
    /// @notice 分发器合约实例（用于接收交换的代币）
    Distributor public immutable distributor;

    /**
     * @notice 交换锁定修饰符，防止重入攻击
     * @dev 在执行交换或添加流动性操作时设置 inSwapAndLiquify 标志
     */
    modifier lockTheSwap() {
        bool prev = inSwapAndLiquify;
        inSwapAndLiquify = true;
        _;
        inSwapAndLiquify = prev;
    }


    /**
     * @notice 初始化 BaseUSDT 合约
     * @dev 创建 USDT 交易对并初始化分发器
     */
    constructor() {
        uniswapV2Pair = IUniswapV2Factory(uniswapV2Router.factory()).createPair(address(this), USDT);
        distributor = new Distributor();
    }
}

/**
 * @title Distributor
 * @notice 代币分发器合约
 * @dev 用于接收和分发交换后的代币，已授权给创建者无限额度
 */
contract Distributor {
    constructor() {
        IERC20(_USDT).approve(msg.sender, type(uint256).max);
    }
}