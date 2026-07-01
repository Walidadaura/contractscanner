// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
/**
 * @title ISTARToken
 * @author SO Simulation Team
 * @notice STAR 代币合约接口
 * @dev 定义了 STAR 代币的标准接口，包括：
 *      - 回收代币功能
 *      - 储备金查询功能
 *      - 交易对地址查询
 */
interface ISTARToken  is IERC20 {
    /**
     * @notice 回收代币到交易对（仅质押合约可调用）
     * @param amount 要回收的代币数量
     */
    function recycle(uint256 amount) external;
    
    /**
     * @notice 获取当前交易对的 USDT 储备金
     * @return reserveU 当前 USDT 储备金数量
     */
    function getCurrentReserveU() external view returns (uint112 reserveU);
    
    /**
     * @notice 获取昨日收盘时的 USDT 储备金
     * @return 昨日收盘时的 USDT 储备金数量
     */
    function getYesterdayCloseReserveU() external view returns (uint112);
    
    /**
     * @notice 获取 Uniswap V2 交易对地址
     * @return 交易对地址
     */
    function uniswapV2Pair() external view returns (address);
    
    /**
     * @notice 处理累积的费用（swap、addLiquidity、分发）
     * @dev 此函数为 permissionless，不依赖 owner 权限
     *      质押/解质押是主要的费用处理触发点
     * @custom:deferred 延迟执行机制：费用在卖出时累积，在质押/解质押时处理
     * @custom:reentrancy 使用 inSwapAndLiquify 标志位防止重入
     * @custom:permissionless 任何人都可以调用此函数
     */
    function processFees() external;
}
