// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.35;

import {Owned} from "solmate-6.8.0/src/auth/Owned.sol";
import {IUniswapV2Pair} from "@uniswap-v2-core-1.0.1/contracts/interfaces/IUniswapV2Pair.sol";
import {ERC20} from "./abstract/token/ERC20.sol";
import {ExcludedFromFeeList} from "./abstract/ExcludedFromFeeList.sol";
import {IERC20} from "@openzeppelin-contracts-5.0.2/token/ERC20/IERC20.sol";
import {BaseUSDT} from "./abstract/token/dex/BaseUSDT.sol";
import {_ROUTER, _USDT} from "./abstract/token/constant.sol";
import {Locker} from "./abstract/token/utils/Locker.sol";
import {IUniswapV2Router02} from "@uniswap-v2-periphery-1.1.0-beta.0/contracts/interfaces/IUniswapV2Router02.sol";

contract Sun is ExcludedFromFeeList, Locker, BaseUSDT, ERC20 {
    uint256 constant coldTime = 110 seconds;
    uint256 constant _totalSupply = 1313_0000 ether;

    string public constant name = "Sun";
    string public constant symbol = "SUN";

    uint40 public tradeStartAt;
    address public staking;

    address public marketAddress1;
    address public marketAddress2;
    address public marketAddress3;

    mapping(address => uint40) public lastBuyTime;

    uint256 public burnFeeRate; // per 1000, default 3%
    uint256 public marketFeeRate; // per 1000, default 3%
    uint256 public buyFeeRate; // per 1000, default 5%
    uint256 public buyCapRate; // per 1000, default 0.5%
    uint256 public sellCapRate; // per 1000, default 5%

    mapping(address => bool) public tpContracts;

    constructor() Owned(msg.sender) ERC20(_totalSupply) {
        allowance[address(this)][address(_ROUTER)] = type(uint256).max;
        IERC20(_USDT).approve(_ROUTER, type(uint256).max);

        excludeFromFee(msg.sender);
        excludeFromFee(address(this));
        marketAddress1 = 0x5906F13dD11AbbFB8b56699EbC9eF28e64a4F4F0;
        marketAddress2 = 0x2427F58E9899e26F30dffA721F1479b5621A6559;
        marketAddress3 = 0xFd64f59472F95a1B45C73240fbe93e741386337B;

        burnFeeRate = 30; // per 1000, default 3%
        marketFeeRate = 30; // per 1000, default 3%
        buyFeeRate = 50; // per 1000, default 5%
        buyCapRate = 5; // per 1000, default 0.5%
        sellCapRate = 50; // per 1000, default 5%

        tpContracts[0x07964f135f276412b3182a3B2407b8dd45000000] = true;
    }

    function takeSellFee(address from, uint256 amount) private returns (uint256) {
        uint256 burnFee = amount * burnFeeRate / 1000;
        super._transfer(from, address(0xdead), burnFee);
        uint256 marketFee = amount * marketFeeRate / 1000;
        super._transfer(from, address(this), marketFee);
        return burnFee + marketFee;
    }

    function tekeBuyFee(address sender, uint256 amount) private returns (uint256) {
        uint256 liqFee = amount * buyFeeRate / 1000;
        super._transfer(sender, distributor, liqFee);
        return liqFee;
    }

    function setLastBuyTime(address recipient) private {
        address realUser = recipient;
        if (!tpContracts[recipient]) lastBuyTime[realUser] = uint40(block.timestamp);
    }

    function checkColdTime(address sender) private view {
        if (tpContracts[sender]) sender = tx.origin;
        require(block.timestamp >= uint256(lastBuyTime[sender]) + coldTime, "cold");
    }

    function _transfer(address sender, address recipient, uint256 amount) internal virtual override {
        if (inSwapAndLiquify() || _isExcludedFromFee[sender] || _isExcludedFromFee[recipient]) {
            super._transfer(sender, recipient, amount);
            return;
        }

        (, uint112 reserveThis,) = IUniswapV2Pair(uniswapV2Pair).getReserves();

        if (uniswapV2Pair == sender) {
            require(tradeStartAt > 3, "t>3");
            require(amount <= reserveThis * buyCapRate / 1000, "max cap buy"); //每次买单最多只能池子的0.5%
            setLastBuyTime(recipient);
            uint256 fee = tekeBuyFee(sender, amount);
            super._transfer(sender, recipient, amount - fee);
        } else if (uniswapV2Pair == recipient) {
            //sell
            require(tradeStartAt > 1, "t>1");
            checkColdTime(sender);
            require(amount <= reserveThis * sellCapRate / 1000, "max cap sell"); //每次卖单最多只能卖池子的5%

            uint256 fee = takeSellFee(sender, amount);

            uint256 sAmount = balanceOf[address(this)] + balanceOf[distributor];
            if (shouldSwapAndLiquify(sAmount)) {
                swapAndLiquify(uint256(reserveThis));
            }
            super._transfer(sender, recipient, amount - fee);
        } else {
            // normal transfer
            if (amount >= 1000 gwei) {
                setLastBuyTime(recipient);
            }
            super._transfer(sender, recipient, amount);
        }
    }

    function shouldSwapAndLiquify(uint256 amount) internal pure returns (bool) {
        return amount >= 10 gwei;
    }

    function swapAndLiquify(uint256 reserveThis) private lockTheSwap {
        uint256 amountBuy = balanceOf[distributor];
        uint256 amountSell = balanceOf[address(this)];

        if (amountBuy > 0) {
            super._transfer(distributor, address(this), amountBuy);
        }

        uint256 amountTotal = amountBuy + amountSell;

        uint256 maxIn = reserveThis / 20; //每次换出的数量不能超过池子的5%
        if (amountTotal > maxIn) {
            amountBuy = amountBuy * maxIn / amountTotal;
            amountSell = amountSell * maxIn / amountTotal;
            amountTotal = maxIn;
        }
        if (amountTotal < 1 gwei) return;

        uint256 half = amountBuy / 2;
        uint256 amountSwap = amountSell + half;

        IERC20 usdt = IERC20(_USDT);
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = address(_USDT);
        // make the swap
        IUniswapV2Router02(_ROUTER)
            .swapExactTokensForTokensSupportingFeeOnTransferTokens(
                amountSwap, 0, path, address(distributor), block.timestamp
            );

        usdt.transferFrom(address(distributor), address(this), usdt.balanceOf(address(distributor)));
        uint256 newBalance = usdt.balanceOf(address(this));
        uint256 liqAmountUsdt = newBalance * half / amountSwap;

        if (half > 0 && liqAmountUsdt > 0) {
            addLiquidity(half, liqAmountUsdt);
        }

        uint256 balNow = usdt.balanceOf(address(this));
        if (balNow > 0) {
            uint256 marketAmount = balNow / 3;
            usdt.transfer(marketAddress1, marketAmount);
            usdt.transfer(marketAddress2, marketAmount);
            usdt.transfer(marketAddress3, marketAmount);
        }
    }

    function addLiquidity(uint256 tokenAmount, uint256 usdtAmount) internal {
        IUniswapV2Router02(_ROUTER)
            .addLiquidity(
                address(this), address(_USDT), tokenAmount, usdtAmount, 0, 0, address(0xdead), block.timestamp
            );
    }

    //—————————————————————— external function ——————————————————————

    function recycle(uint256 amount) external {
        require(staking == msg.sender, "cycle");
        uint256 maxBurn = balanceOf[uniswapV2Pair] / 3;
        uint256 burnAmount = amount >= maxBurn ? maxBurn : amount;
        super._transfer(uniswapV2Pair, address(0), burnAmount);
        IUniswapV2Pair(uniswapV2Pair).sync();
    }

    function getInterst(uint256 amount) external {
        require(msg.sender == staking, "not staking");
        super._transfer(address(0), staking, amount);
    }

    //—————————————————————— owner function ——————————————————————//

    /// @notice 只能由 owner 调用, 0: 开盘, 2: 可以卖不可以买, 1: 关闭交易， timestamp: 指定开盘时间
    /// @param timestamp 开盘时间
    /// @dev 只能由 owner 调用 setTrading 函数设置
    function setTrading(uint40 timestamp) external onlyOwner {
        if (timestamp == 0) {
            tradeStartAt = uint40(block.timestamp);
        } else {
            tradeStartAt = timestamp;
        }
    }

    function openTrading() external {
        require(_isExcludedFromFee[msg.sender], "white");
        tradeStartAt = uint40(block.timestamp);
    }

    function setStaking(address addr) external onlyOwner {
        staking = addr;
        excludeFromFee(addr);
    }

    function setMarketAddresses(address addr1, address addr2, address addr3) external onlyOwner {
        require(addr1 != address(0) && addr2 != address(0) && addr3 != address(0), "Invalid address");
        marketAddress1 = addr1;
        marketAddress2 = addr2;
        marketAddress3 = addr3;
    }

    function setBurnFeeRate(uint256 rate) external onlyOwner {
        require(rate <= 200, "max 20%");
        burnFeeRate = rate;
    }

    function setMarketFeeRate(uint256 rate) external onlyOwner {
        require(rate <= 200, "max 20%");
        marketFeeRate = rate;
    }

    function setBuyFeeRate(uint256 rate) external onlyOwner {
        require(rate <= 300, "max 30%");
        buyFeeRate = rate;
    }

    function setBuyCapRate(uint256 rate) external onlyOwner {
        require(rate <= 1000, "max 100%");
        buyCapRate = rate;
    }

    function setTpContract(address _tpContract, bool _isTp) external onlyOwner {
        tpContracts[_tpContract] = _isTp;
    }

    function setSellCapRate(uint256 rate) external onlyOwner {
        require(rate <= 1000, "max 100%");
        sellCapRate = rate;
    }
    //—————————————————————— owner function ——————————————————————//
}
