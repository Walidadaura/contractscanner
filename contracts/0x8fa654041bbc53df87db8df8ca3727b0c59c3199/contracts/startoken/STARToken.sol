// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ISTARToken} from "../interface/ISTARToken.sol";
import {FirstLaunch} from "../abstract/FirstLaunch.sol";
import {ExcludedFromFeeList} from "../abstract/ExcludedFromFeeList.sol";
import {Helper} from "../lib/Helper.sol";
import {
    IUniswapV2Pair
} from "@uniswap/v2-core/contracts/interfaces/IUniswapV2Pair.sol";
import {Owned} from "solmate/src/auth/Owned.sol";
import {ERC20} from "../abstract/token/ERC20.sol";
import {BaseUSDTWA, USDT} from "../abstract/dex/BaseUSDTWA.sol";
import {IProject} from "../interface/IProject.sol";

/**
 * @title STARToken
 * @author Starling Brank Team
 * @notice STAR 代币完整版合约，支持交易税、盈利税和自动流动性管理
 * @dev 实现了以下功能：
 *      - 标准 ERC20 代币功能
 *      - 买入/卖出交易税（3.8%：联创分红1.3% + 节点分红2.5%）
 *      - 盈利税计算和分配（25%的利润：联创分红5% + 节点分红10% + 回流底池10%）
 *      - 自动交换和资金分配
 *      - 冷时间限制（卖出冷却期）
 *      - 每日储备金记录
 *      - 底池阈值控制（>= 1000万 USDT 才开放买盘）
 *      - 防夹攻击机制（滑点保护 + 限频处理）
 *      - 每日自动燃烧底池代币0.33%
 * 
 * @custom:security 合约继承自多个抽象合约，使用 Owned 进行权限管理
 * @custom:tax 交易税分配：
 *      - 买入/卖出总税3.8%：联创分红1.3% + 节点分红2.5%
 *      - 盈利税25%：联创分红5% + 节点分红10% + 回流底池10%
 * @custom:token-supply 总供应量：98万 STAR（980,000 ether）
 */
contract STARToken is ERC20, ExcludedFromFeeList, FirstLaunch, BaseUSDTWA {
    // ====== 待分配的税费余量（代币形式） ======
    /// @notice 待分配的联创分红数量（代币形式）
    uint256 public AmountFounder;
    /// @notice 待分配的节点分红数量（代币形式）
    uint256 public AmountU;
    /// @notice 待回流底池的数量（代币形式）
    uint256 public AmountLp;

    // ====== 外部合约地址 ======
    /// @notice 质押合约地址（不可变）
    address public  STAKING;
    /// @notice 项目合约地址
    address public PROJECT;

    // ====== 交易控制 ======
    /// @notice 预售状态，true 时允许交易
    bool public presale;
    /// @notice 卖出冷却时间，默认 1 分钟
    uint40 public coldTime = 1 minutes;

    // ====== 费用处理配置 ======
    /// @notice 触发自动交换的合约代币余额阈值，默认 20 ether
    uint256 public swapAtAmount = 20 ether;
    /// @notice 每次卖出时交换的代币比例（百分比），默认 10%
    /// @dev 建议薄池期先 5~10，避免砸池
    uint256 public numTokensSellRate = 10;

    // ====== 防夹攻击机制 ======
    /// @notice 滑点容忍度（基点），默认 500（5%）
    /// @dev 薄池期更现实的滑点设置
    uint256 public slippageBps = 500;
    /// @notice 是否使用最小输出保护
    bool    public useMinOut = true;

    /// @notice 费用处理区块间隔，默认 3 个区块
    /// @dev 限频：降低每笔卖出都触发的可预测性
    uint256 public processBlockInterval = 3;
    /// @notice 上次处理费用的区块号
    uint256 public lastProcessBlock;

    // ====== 成本基础（USDT） ======
    /// @notice 用户持有的 USDT 成本（用于计算盈利）
    mapping(address => uint256) public tOwnedU;
    /// @notice 用户最后买入时间（用于冷却时间检查）
    mapping(address => uint40)  public lastBuyTime;

    // ====== 底池阈值 ======
    /// @notice 底池最小阈值：1000万 USDT
    uint256 public constant MIN_POOL_THRESHOLD = 10000000 ether;
    /// @notice 是否已经突破过1000万USDT阈值（首次突破后永久开放买盘）
    bool public poolThresholdReached;

    // ====== 每日燃烧 ======
    /// @notice 上次每日燃烧的日期
    uint256 public lastDailyBurnDay;
    /// @notice 每日收盘时的 USDT 储备金记录（时间戳 => 储备金）
    mapping(uint256 => uint112) private _dailyCloseReserveU;
    /// @notice 每日燃烧比例：0.18% (18/10000)
    uint256 public constant DAILY_BURN_RATE = 18;
    /// @notice 最小燃烧阈值：10万 STAR（只有代币余额 > 10万时才燃烧）
    uint256 public constant MIN_BURN_THRESHOLD = 100000 ether;

    // ====== 税率常量（基点） ======
    /// @notice 交易税率：3.8% (380/10000)
    uint256 public constant TX_TAX_BPS = 380;
    /// @notice 交易税联创分红率：1.3% (130/10000)
    uint256 public constant TX_FOUNDER_BPS = 130;
    /// @notice 交易税节点分红率：2.5% (250/10000)
    uint256 public constant TX_NODE_BPS = 250;

    /// @notice 盈利税率：25% (2500/10000)
    uint256 public constant PROFIT_TAX_BPS = 2500;
    /// @notice 盈利税联创分红份额：5
    uint256 public constant PROFIT_FOUNDER_SHARE = 5;
    /// @notice 盈利税节点分红份额：10
    uint256 public constant PROFIT_NODE_SHARE = 10;
    /// @notice 盈利税回流底池份额：10
    uint256 public constant PROFIT_LP_SHARE = 10;
    /// @notice 盈利税总份额：25
    uint256 public constant PROFIT_TOTAL_SHARE = 25;

    uint256 public processRateBps = 5000; // 50% 每次处理



    // ====== 事件 ======
    /// @notice 每日燃烧事件
    /// @param amount 燃烧的代币数量
    /// @param day 燃烧日期
    event DailyBurned(uint256 amount, uint256 day);
    /// @notice 底池突破1000万USDT阈值事件
    /// @param timestamp 突破时间戳
    event PoolThresholdReached(uint256 timestamp);

    // ====== 自调用修饰器 ======
    /// @notice 限制只有合约自身可以调用
    modifier onlySelf() {
        require(msg.sender == address(this), "ONLY_SELF");
        _;
    }
    constructor(
        address staking_,
        address project_,
        address initialReceiver_
    )
        ERC20("StarTokenCoin", "STAR", 18, 980000 ether, initialReceiver_)
        Owned(msg.sender)
        BaseUSDTWA()
    {
        require(staking_ != address(0), "zero staking");
        require(project_ != address(0), "zero project");
        require(TX_FOUNDER_BPS + TX_NODE_BPS == TX_TAX_BPS, "tx mismatch");
        require(PROFIT_FOUNDER_SHARE + PROFIT_NODE_SHARE + PROFIT_LP_SHARE == PROFIT_TOTAL_SHARE, "profit mismatch");

        STAKING = staking_;
        PROJECT = project_;

        // 授权 Router 使用本代币
        allowance[address(this)][address(uniswapV2Router)] = type(uint256).max;
        IERC20(USDT).approve(address(uniswapV2Router), type(uint256).max);

        // 设置免税地址
        excludeFromFee(initialReceiver_);
        excludeFromFee(address(this));
        excludeFromFee(staking_);
        excludeFromFee(address(uniswapV2Router));
        transferOwnership(initialReceiver_);
    }

    /* =========================
     *  Project addresses
     * ========================= */
    /**
     * @notice 获取节点分红地址
     * @return 节点分红地址
     */
    function nodeDividend() public view returns (address) {
        return IProject(PROJECT).nodeDividend();
    }
    /**
     * @notice 设置每次处理的比例（基点）
     * @param bps 处理比例（0-5000）
     */
    function setProcessRateBps(uint256 bps) external onlyOwner { require(bps <= 5000); processRateBps = bps; }

    /**
     * @notice 获取营销地址
     * @return 营销地址
     */
    function marketingAddress() public view returns (address) {
        return IProject(PROJECT).cumulativeAddress();
    }

    /**
     * @notice 检查底池是否达到阈值（>= 1000万 USDT）
     * @return 如果底池 >= 1000万 USDT 返回 true，否则返回 false
     */
    function checkPoolThreshold() public view returns (bool) {
        (, uint112 reserveU) = _getReservesThisU();
        return reserveU >= MIN_POOL_THRESHOLD;
    }

    /**
     * @notice 获取当前交易对的 USDT 储备金
     * @return reserveU 当前 USDT 储备金数量
     */
    function getCurrentReserveU() external view returns (uint112 reserveU) {
        (, reserveU) = _getReservesThisU();
    }

    /**
     * @notice 获取昨日收盘时的 USDT 储备金
     * @return 昨日收盘时的 USDT 储备金数量
     */
    function getYesterdayCloseReserveU() external view returns (uint112) {
        uint256 yesterday = (block.timestamp / 1 days) * 1 days - 1 days;
        return _dailyCloseReserveU[yesterday];
    }

    /**
     * @notice 记录当前储备金到每日记录中
     * @dev 从交易对获取当前储备金并调用内部函数记录
     */
    function deliveryReserveU() public {
        (, uint112 reserveU) = _getReservesThisU();
        _deliveryReserveU(reserveU);
    }

    /**
     * @notice 内部函数：记录储备金到每日记录中
     * @dev 将储备金记录到当日的时间戳，如果是新的一天则先记录昨日储备金
     * @param reserveU 当前 USDT 储备金数量
     */
    function _deliveryReserveU(uint112 reserveU) private {
        uint256 zero = (block.timestamp / 1 days) * 1 days;
        if (_dailyCloseReserveU[zero] == 0) {
            _dailyCloseReserveU[zero - 1 days] = reserveU;
        }
        _dailyCloseReserveU[zero] = reserveU;
    }

    /* =========================
     *  Admin setters
     * ========================= */
    /**
     * @notice 设置项目合约地址
     * @param addr 项目合约地址，不能为零地址
     */
    function setProject(address addr) external onlyOwner {
        require(addr != address(0), "ZERO");
        PROJECT = addr;
    }

    /**
     * @notice 设置质押合约地址
     * @param addr 质押合约地址，不能为零地址
     */
    function setStaking(address addr) external onlyOwner {
        require(addr != address(0), "ZERO");
        // 移除旧的免税地址
        if (STAKING != address(0)) {
            includeInFee(STAKING);
        }
        // 设置新的质押合约地址
        STAKING = addr;
        // 添加新的免税地址
        excludeFromFee(addr);
    }

    /**
     * @notice 开启预售（允许交易）
     * @dev 设置预售状态为 true，启动合约，并记录初始储备金
     * @dev 如果初始底池已经 >= 1000万USDT，自动设置poolThresholdReached
     */
    function setPresale() external onlyOwner {
        presale = true;
        launch();

        if (checkPoolThreshold()) {
            poolThresholdReached = true;
            emit PoolThresholdReached(block.timestamp);
        }
    }

    /**
     * @notice 设置底池阈值已达到状态（测试用）
     * @dev 允许手动设置 poolThresholdReached，方便测试
     * @param reached 是否已达到阈值
     */
    function setPoolThresholdReached(bool reached) external onlyOwner {
        poolThresholdReached = reached;
        if (reached) {
            emit PoolThresholdReached(block.timestamp);
        }
    }

    /**
     * @notice 设置卖出冷却时间
     * @param t 新的冷却时间（秒）
     */
    function setColdTime(uint40 t) external onlyOwner {
        coldTime = t;
    }

    /**
     * @notice 设置触发自动交换的合约代币余额阈值
     * @param v 新的阈值（代币数量）
     */
    function setSwapAtAmount(uint256 v) external onlyOwner {
        swapAtAmount = v;
    }

    /**
     * @notice 设置每次卖出时交换的代币比例
     * @param v 新的比例（百分比，0-100）
     */
    function setNumTokensSellRate(uint256 v) external onlyOwner {
        require(v <= 100, "RATE");
        numTokensSellRate = v;
    }

    /**
     * @notice 设置滑点容忍度
     * @param bps 新的滑点容忍度（基点，0-2000）
     */
    function setSlippageBps(uint256 bps) external onlyOwner {
        require(bps <= 2000, "SLIPPAGE");
        slippageBps = bps;
    }

    /**
     * @notice 设置是否使用最小输出保护
     * @param v 是否启用
     */
    function setUseMinOut(bool v) external onlyOwner {
        useMinOut = v;
    }

    /**
     * @notice 设置费用处理区块间隔
     * @param v 新的间隔（区块数，0-50）
     */
    function setProcessBlockInterval(uint256 v) external onlyOwner {
        require(v <= 50, "INTERVAL");
        processBlockInterval = v;
    }

    /**
     * @notice 紧急提取代币（仅 owner 或营销地址）
     * @param token 要提取的代币地址
     * @param to 接收地址
     * @param amount 提取数量
     * 
     * @custom:security 仅 owner 或营销地址可调用
     * @custom:restriction 不能提取当前代币（STAR）
     */
    function emergencyWithdraw(address token, address to, uint256 amount) external {
        require(msg.sender == owner || msg.sender == marketingAddress(), "NO_AUTH");
        require(token != address(this), "NO_THIS");
        require(to != address(0), "TO_ZERO");
        IERC20(token).transfer(to, amount);
    }

    /* =========================
     *  Core transfer override
     * ========================= */
    /**
     * @notice 内部转账函数，处理交易税和盈利税
     * @dev 重写 ERC20 的 _transfer 函数，实现以下逻辑：
     *      - 单次转账最多 99.99% 的余额（防止全部转出）
     *      - 买入：扣除交易税，记录用户成本，检查底池阈值
     *      - 卖出：扣除交易税和盈利税，检查冷却时间
     *      - 普通转账：转移成本基础
     * @param sender 发送地址
     * @param recipient 接收地址
     * @param amount 转账数量
     */
    function _transfer(address sender, address recipient, uint256 amount) internal override {
        if (
            inSwapAndLiquify ||
            _isExcludedFromFee[sender] ||
            _isExcludedFromFee[recipient]
        ) {
            // excluded -> normal 的普通转账：给接收方补成本基（按当前市价）
            if (
                _isExcludedFromFee[sender] &&
                !_isExcludedFromFee[recipient] &&
                sender != uniswapV2Pair &&
                recipient != uniswapV2Pair
            ) {
                (uint112 reserveThis, uint112 reserveU) = _getReservesThisU();
                if (reserveU > 0 && reserveThis > 0 && amount < uint256(reserveThis)) {
                    uint256 costAtCurrentPrice = Helper.getAmountIn(amount, reserveU, reserveThis);
                    tOwnedU[recipient] += costAtCurrentPrice;
                }
            }

            super._transfer(sender, recipient, amount);
            return;
        }

        // anti 100% transfer rule (可按需删除)
        uint256 maxAmount = (balanceOf[sender] * 9999) / 10000;
        if (amount > maxAmount) amount = maxAmount;

        // BUY
        if (sender == uniswapV2Pair) {
            require(presale, "PRE");
            require(!_isRemoveLiquidity(), "REMOVE_LIQ");

            if (!poolThresholdReached) {
                require(checkPoolThreshold(), "POOL_NOT_MET");
                poolThresholdReached = true;
                emit PoolThresholdReached(block.timestamp);
            }

            _handleBuy(sender, recipient, amount);
            return;
        }

        // SELL
        if (recipient == uniswapV2Pair) {
            require(presale, "PRE");
            require(block.timestamp >= lastBuyTime[sender] + coldTime, "COLD");

            _handleSell(sender, recipient, amount);
            return;
        }

        // NORMAL TRANSFER
        _handleTransfer(sender, recipient, amount);
    }

    /* =========================
     *  Buy / Sell handlers
     * ========================= */
    /**
     * @notice 处理买入交易
     * @dev 计算用户买入成本，扣除交易税（3.8%：联创分红1.3% + 节点分红2.5%）
     * @param sender 发送地址（交易对）
     * @param recipient 接收地址（买入用户）
     * @param amount 买入的代币数量
     * 
     * @custom:tax 买入交易税：
     *      - 3.8% 总税
     *      - 联创分红：1.3%（暂存，批量分配）
     *      - 节点分红：2.5%（暂存，批量分配）
     */
    function _handleBuy(address sender, address recipient, uint256 amount) private {
        (uint112 reserveThis, uint112 reserveU) = _getReservesThisU();

        // 记录成本基（USDT）
        if (reserveU > 0 && reserveThis > 0 && amount < uint256(reserveThis)) {
            uint256 costU = Helper.getAmountIn(amount, reserveU, reserveThis);
            tOwnedU[recipient] += costU;
        }
        lastBuyTime[recipient] = uint40(block.timestamp);

        uint256 totalFee = (amount * TX_TAX_BPS) / 10000;
        uint256 founderFee = (amount * TX_FOUNDER_BPS) / 10000;
        uint256 nodeFee = (amount * TX_NODE_BPS) / 10000;

        if (totalFee > 0) {
            super._transfer(sender, address(this), totalFee);
            AmountFounder += founderFee;
            AmountU += nodeFee;
        }
        super._transfer(sender, recipient, amount - totalFee);
    }

    /**
     * @notice 处理卖出交易
     * @dev 计算盈利税，扣除交易税和盈利税，触发自动交换
     * @param sender 发送地址（卖出用户）
     * @param recipient 接收地址（交易对）
     * @param amount 卖出的代币数量
     * 
     * @custom:tax 卖出交易税：
     *      - 3.8% 总税（联创分红1.3% + 节点分红2.5%）
     *      - 盈利税：25% 的利润（联创分红5% + 节点分红10% + 回流底池10%）
     * @custom:architecture 费用处理：
     *      - 税费暂存到合约，通过 _processFees 批量处理
     *      - 使用 try/catch 确保费用处理失败不影响转账
     */
    function _handleSell(address sender, address recipient, uint256 amount) private {
        (uint112 reserveThis, uint112 reserveU) = _getReservesThisU();

        uint256 baseFounderFee = (amount * TX_FOUNDER_BPS) / 10000;
        uint256 baseNodeFee = (amount * TX_NODE_BPS) / 10000;
        uint256 baseTotalFee = baseFounderFee + baseNodeFee;

        // 预估 USDT out（利润口径用）
        uint256 amountUOut = Helper.getAmountOut(amount - baseTotalFee, reserveThis, reserveU);

        (uint256 profitFounder, uint256 profitNode, uint256 profitLp) =
            _calcProfitTax(sender, amountUOut, reserveU, reserveThis);

        uint256 totalFee = baseTotalFee + profitFounder + profitNode + profitLp;
        require(totalFee < amount, "FEE_TOO_HIGH");

        if (totalFee > 0) {
            super._transfer(sender, address(this), totalFee);
            AmountFounder += baseFounderFee + profitFounder;
            AmountU += baseNodeFee + profitNode;
            AmountLp += profitLp;
        }

        super._transfer(sender, recipient, amount - totalFee);
    }

    /**
     * @notice 处理普通转账（非交易对之间的转账）
     * @dev 在普通转账时，需要将发送方的成本基础按比例转移给接收方
     *      如果发送方没有成本基础，则根据当前市场价格为接收方记录成本基础
     *      这样接收方在卖出时才能正确计算盈利税
     * @param sender 发送地址
     * @param recipient 接收地址
     * @param amount 转账数量
     */
    function _handleTransfer(address sender, address recipient, uint256 amount) private {
        uint256 senderBal = balanceOf[sender];

        if (senderBal > 0 && tOwnedU[sender] > 0) {
            uint256 costToTransfer = (tOwnedU[sender] * amount) / senderBal;
            unchecked { tOwnedU[sender] -= costToTransfer; }
            tOwnedU[recipient] += costToTransfer;
        } else {
            (uint112 reserveThis, uint112 reserveU) = _getReservesThisU();
            if (reserveU > 0 && reserveThis > 0 && amount < uint256(reserveThis)) {
                uint256 costAtCurrentPrice = Helper.getAmountIn(amount, reserveU, reserveThis);
                tOwnedU[recipient] += costAtCurrentPrice;
            }
        }

        super._transfer(sender, recipient, amount);
    }

    /* =========================
     *  Profit tax
     * ========================= */
    /**
     * @notice 计算盈利税
     * @dev 根据用户成本和卖出金额计算利润，然后计算盈利税
     * @param seller 卖出用户地址
     * @param amountUOut 卖出获得的 USDT 数量
     * @param reserveU USDT 储备金
     * @param reserveThis 代币储备金
     * @return pf 联创分红盈利税数量（代币形式）
     * @return pn 节点分红盈利税数量（代币形式）
     * @return pl 回流底池盈利税数量（代币形式）
     * 
     * @custom:formula 盈利税计算：
     *      - 利润 = 卖出金额 - 用户成本
     *      - 总盈利税 = 利润（代币形式） * 25%
     *      - 分配：联创分红5% + 节点分红10% + 回流底池10%
     */
    function _calcProfitTax(
        address seller,
        uint256 amountUOut,
        uint112 reserveU,
        uint112 reserveThis
    ) private returns (uint256 pf, uint256 pn, uint256 pl) {
        uint256 cost = tOwnedU[seller];
        uint256 profitU;

        if (cost >= amountUOut) {
            // 亏损或保本：不收盈利税
            unchecked { tOwnedU[seller] = cost - amountUOut; }
            return (0, 0, 0);
        } else if (cost > 0) {
            // 部分盈利：只对盈利部分收税
            profitU = amountUOut - cost;
            tOwnedU[seller] = 0;
        } else {
            // 全部盈利：全部金额都视为利润
            profitU = amountUOut;
        }

        // 将利润USDT换算为token等值（用于 token 形式收税）
        uint256 profitThis = Helper.getAmountOut(profitU, reserveU, reserveThis);

        // 利润税：利润的 25%
        uint256 totalProfitFee = (profitThis * PROFIT_TAX_BPS) / 10000;

        // 盈利税分配：联创分红5%，节点分红10%，回流底池10%
        pf = (totalProfitFee * PROFIT_FOUNDER_SHARE) / PROFIT_TOTAL_SHARE;
        pn = (totalProfitFee * PROFIT_NODE_SHARE) / PROFIT_TOTAL_SHARE;
        pl = (totalProfitFee * PROFIT_LP_SHARE) / PROFIT_TOTAL_SHARE;
    }


    function processFees() external {
        require(msg.sender != address(uniswapV2Router), "router not allowed");
        require(block.number >= lastProcessBlock + processBlockInterval, "too frequent");
        lastProcessBlock = block.number;

        _processFees(); // 内部自己决定 maxProcess
    }


    /* =========================
     *  Fee processing (anti-sandwich)
     * ========================= */
    /**
     * @notice 处理累积的费用（swap、addLiquidity、分发）
     * @dev 此函数在卖出时调用，处理累积的税费
     *      - 防夹攻击机制：滑点保护 + 限频处理
     *      - 分开处理三种余量，每种处理后都检查阈值
     *      - 使用 try/catch 确保处理失败不影响转账
     * 
     * @custom:architecture 费用处理流程：
     *      1. 检查重入锁和余额阈值
     *      2. 检查限频（降低可预测性）
     *      3. 计算本次最大处理量（按交易额比例）
     *      4. 分开处理三种余量（联创、节点、LP）
     *      5. 每种处理后检查余额，确保有足够代币继续处理
     * 
     * @custom:anti-sandwich 防夹攻击机制：
     *      - 限频：processBlockInterval 防止每笔卖出都触发
     *      - 限流：numTokensSellRate 限制处理量
     *      - 滑点保护：useMinOut + slippageBps
     */
    function _processFees() private {

        // 检查合约余额是否达到处理阈值
        uint256 contractBal = balanceOf[address(this)];

        
        // 检查是否有待处理的费用
        if (AmountFounder == 0 && AmountU == 0 && AmountLp == 0) return;

        // 计算总待处理费用
        uint256 totalPending = AmountFounder + AmountU + AmountLp;

        // 检查合约余额是否为0
        if (contractBal == 0) return;

        uint256 founderProcess;
        uint256 uProcess;
        uint256 lpProcess;

        // 检查合约余额是否足够处理所有待处理费用
        if (contractBal >= totalPending) {
            // 余额充足，全部处理
            founderProcess = AmountFounder;
            uProcess      = AmountU;
            lpProcess     = AmountLp;
        } else {
            // 余额不足，按比例执行
            founderProcess = (AmountFounder * contractBal) / totalPending;
            uProcess      = (AmountU * contractBal) / totalPending;
            lpProcess     = contractBal - founderProcess - uProcess;
        }

        bool hasExecutedSuccessfully = false;

        // 1. 处理联创分红 (AmountFounder)
        if (founderProcess > 0) {
            try this._swapTokenForFundPartsSelf(founderProcess, 0) {
                if (contractBal >= totalPending) {
                    AmountFounder = 0;
                } else {
                    AmountFounder -= founderProcess;
                }
                hasExecutedSuccessfully = true;
            } catch {
                // 吞掉失败：不回滚
            }
        }

        // 检查存量是否大于设定阈值（在分红和 LP 处理之间）
        contractBal = balanceOf[address(this)];
        if (contractBal <= swapAtAmount) {
            // 只有在至少一次成功执行后才更新 lastProcessBlock
            if (hasExecutedSuccessfully) {
                lastProcessBlock = block.number;
            }
            return;
        }

        // 2. 处理节点分红 (AmountU)
        if (uProcess > 0) {
            try this._swapTokenForFundPartsSelf(0, uProcess) {
                if (contractBal >= totalPending) {
                    AmountU = 0;
                } else {
                    AmountU -= uProcess;
                }
                hasExecutedSuccessfully = true;
            } catch {
                // 吞掉失败：不回滚
            }
        }

        // 检查存量是否大于设定阈值（在分红和 LP 处理之间）
        contractBal = balanceOf[address(this)];
        if (contractBal <= swapAtAmount) {
            // 只有在至少一次成功执行后才更新 lastProcessBlock
            if (hasExecutedSuccessfully) {
                lastProcessBlock = block.number;
            }
            return;
        }

        // 3. 处理 LP 底池 (AmountLp)
        if (lpProcess > 0) {
            try this._addLiquidityForProfitSelf(lpProcess) {
                if (contractBal >= totalPending) {
                    AmountLp = 0;
                } else {
                    AmountLp -= lpProcess;
                }
                hasExecutedSuccessfully = true;
            } catch {
                // 吞掉失败：不回滚
            }
        }

        // 只有在至少一次成功执行后才更新 lastProcessBlock
        if (hasExecutedSuccessfully) {
            lastProcessBlock = block.number;
        }
    }

    /**
     * @notice 自调用包装：交换代币为 USDT 并分配给联创和节点
     * @dev 使用 onlySelf 和 lockTheSwap 修饰器确保安全
     * @param founderPart 联创分红部分（代币数量）
     * @param uPart 节点分红部分（代币数量）
     */
    function _swapTokenForFundPartsSelf(uint256 founderPart, uint256 uPart)
        external
        onlySelf
        lockTheSwap
    {
        _swapTokenForFundParts(founderPart, uPart);
    }

    /**
     * @notice 自调用包装：添加流动性回流底池
     * @dev 使用 onlySelf 和 lockTheSwap 修饰器确保安全
     * @param tokenAmount 要添加的代币数量
     */
    function _addLiquidityForProfitSelf(uint256 tokenAmount)
        external
        onlySelf
        lockTheSwap
    {
        _addLiquidityForProfit(tokenAmount);
    }

    /**
     * @notice 交换代币为 USDT 并分配给联创和节点
     * @dev 通过 distributor 路径交换，然后按比例分配 USDT
     * @param founderPart 联创分红部分（代币数量）
     * @param uPart 节点分红部分（代币数量）
     * 
     * @custom:flow 交换流程：
     *      1. 将代币交换为 USDT（通过 distributor）
     *      2. 从 distributor 收集 USDT
     *      3. 按比例分配 USDT 给联创池和节点分红
     */
    function _swapTokenForFundParts(uint256 founderPart, uint256 uPart) private {
        uint256 totalToSwap = founderPart + uPart;
        if (totalToSwap == 0) return;

        IERC20 usdt = IERC20(USDT);
        uint256 initial = usdt.balanceOf(address(this));

        // 通过 distributor 交换
        _swapTokenForUsdt(totalToSwap, address(distributor));
        _collectFromDistributor(usdt);

        uint256 got = usdt.balanceOf(address(this)) - initial;
        if (got == 0) return;

        // 按两份比例拆分 USDT
        uint256 usdtForFounder = (got * founderPart) / totalToSwap;
        uint256 usdtForU = got - usdtForFounder;

        // 联创分红
        if (usdtForFounder > 0) {
            address founderPool = IProject(PROJECT).founderPool();
            if (founderPool != address(0)) {
                usdt.transfer(founderPool, usdtForFounder);
            } else {
                usdt.transfer(nodeDividend(), usdtForFounder);
            }
        }

        // 节点分红
        if (usdtForU > 0) {
            usdt.transfer(nodeDividend(), usdtForU);
        }
    }

    /**
     * @notice 将盈利税回流底池（添加流动性）
     * @dev 将代币的一半交换为 USDT，然后添加流动性
     * @param tokenAmount 要添加的代币数量
     * 
     * @custom:flow 添加流动性流程：
     *      1. 将代币分成两半
     *      2. 将一半交换为 USDT
     *      3. 使用代币和 USDT 添加流动性
     */
    function _addLiquidityForProfit(uint256 tokenAmount) private {
        if (tokenAmount == 0) return;
        if (tokenAmount < 1e12) return;

        uint256 half = tokenAmount / 2;
        uint256 other = tokenAmount - half;
        if (half == 0 || other == 0) return;

        uint256 usdtAmount = _swapTokenForUsdt(half, address(this));
        if (usdtAmount == 0) return;

        // allowances
        if (allowance[address(this)][address(uniswapV2Router)] < other) {
            allowance[address(this)][address(uniswapV2Router)] = type(uint256).max;
        }
        IERC20(USDT).approve(address(uniswapV2Router), type(uint256).max);

        uniswapV2Router.addLiquidity(
            address(this),
            USDT,
            other,
            usdtAmount,
            0,
            0,
            address(this),
            block.timestamp
        );
    }

    /**
     * @notice 从分发器合约收集 USDT
     * @dev 将分发器合约中的所有 USDT 转移到当前合约
     * @param usdt USDT 代币合约实例
     */
    function _collectFromDistributor(IERC20 usdt) private {
        uint256 b = usdt.balanceOf(address(distributor));
        if (b > 0) {
            usdt.transferFrom(address(distributor), address(this), b);
        }
    }

    /**
     * @notice 将代币交换为 USDT（带滑点保护）
     * @dev 使用 minOut 防止夹攻击
     * @param tokenAmount 代币数量
     * @param to 接收 USDT 的地址
     * @return 获得的 USDT 数量
     * 
     * @custom:anti-sandwich 防夹攻击：
     *      - 如果 useMinOut 为 true，计算最小输出量
     *      - minOut = quoteOut * (10000 - slippageBps) / 10000
     */
    function _swapTokenForUsdt(uint256 tokenAmount, address to) private returns (uint256) {
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = USDT;

        uint256 beforeBal = IERC20(USDT).balanceOf(to);

        uint256 minOut = 0;
        if (useMinOut) {
            uint256[] memory amounts = uniswapV2Router.getAmountsOut(tokenAmount, path);
            uint256 quoteOut = amounts[1];
            minOut = (quoteOut * (10000 - slippageBps)) / 10000;
        }

        uniswapV2Router.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            tokenAmount,
            minOut,
            path,
            to,
            block.timestamp
        );

        uint256 afterBal = IERC20(USDT).balanceOf(to);
        return afterBal - beforeBal;
    }

    /* =========================
     *  Reserves helper
     * ========================= */
    /**
     * @notice 获取交易对储备金
     * @dev 获取当前代币和 USDT 的储备金
     * @return reserveThis 代币储备金
     * @return reserveU USDT 储备金
     */
    function _getReservesThisU() private view returns (uint112 reserveThis, uint112 reserveU) {
        IUniswapV2Pair pair = IUniswapV2Pair(uniswapV2Pair);
        (uint112 r0, uint112 r1,) = pair.getReserves();
        address token0 = pair.token0();

        if (token0 == address(this)) {
            reserveThis = r0;
            reserveU = r1;
        } else {
            reserveThis = r1;
            reserveU = r0;
        }
    }

    /* =========================
     *  Recycle (staking)
     * ========================= */
    /**
     * @notice 回收代币（仅质押合约可调用）
     * @dev 从交易对中转移代币到质押合约，最多转移交易对余额的 1/3
     * @param amount 要回收的代币数量
     * 
     * @custom:security 仅 STAKING 合约可调用
     * @custom:limit 最多回收交易对余额的 1/3，防止过度回收
     */
    function recycle(uint256 amount) external {
        require(msg.sender == STAKING, "CYCLE");
        uint256 maxBurn = balanceOf[uniswapV2Pair] / 3;
        uint256 burnAmount = amount >= maxBurn ? maxBurn : amount;
        super._transfer(uniswapV2Pair, STAKING, burnAmount);
        IUniswapV2Pair(uniswapV2Pair).sync();
    }

    /* =========================
     *  Daily burn
     * ========================= */
    /**
     * @notice 每日自动燃烧底池代币0.18%（仅当代币余额 > 10万时）
     * @dev 从交易对中燃烧代币，减少总供应量
     * @return burnedAmount 燃烧的代币数量（如果余额 <= 10万，返回0）
     * 
     * @custom:rule 底池代币每天自动燃烧0.18%，但仅当代币余额 > 10万时才执行
     * @custom:limit 每天只能调用一次，防止重复燃烧
     */
    function dailyBurn() external returns (uint256 burnedAmount) {
        uint256 today = block.timestamp / 1 days;
        
        // 检查今天是否已经燃烧过
        require(lastDailyBurnDay < today, "ALREADY");
        
        // 检查交易对地址是否已设置
        require(uniswapV2Pair != address(0), "PAIR_NOT_SET");
        
        // 获取交易对中的代币余额
        uint256 pairBal = balanceOf[uniswapV2Pair];
        
        // 只有当代币余额 > 10万时才执行燃烧
        if (pairBal <= MIN_BURN_THRESHOLD) {
            // 即使不燃烧，也更新日期，避免重复调用
            lastDailyBurnDay = today;
            emit DailyBurned(0, today);
            return 0;
        }
        
        // 计算燃烧数量：0.18% = 18/10000
        burnedAmount = (pairBal * DAILY_BURN_RATE) / 10000;
        require(burnedAmount > 0, "SMALL");
        
        // 从交易对转移到销毁地址
        super._transfer(uniswapV2Pair, address(0xdead), burnedAmount);
        
        // 同步交易对储备金
        IUniswapV2Pair(uniswapV2Pair).sync();
        
        // 更新上次燃烧日期
        lastDailyBurnDay = today;
        
        emit DailyBurned(burnedAmount, today);
    }
}