// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.35;

import {Owned} from "solmate-6.8.0/src/auth/Owned.sol";
import {IUniswapV2Pair} from "@uniswap-v2-core-1.0.1/contracts/interfaces/IUniswapV2Pair.sol";
import {ExcludedFromFeeList} from "./abstract/ExcludedFromFeeList.sol";
import {_ROUTER, _USDT} from "./abstract/token/constant.sol";
import {Locker} from "./abstract/token/utils/Locker.sol";
import {IUniswapV2Router02} from "@uniswap-v2-periphery-1.1.0-beta.0/contracts/interfaces/IUniswapV2Router02.sol";
import {Math} from "@openzeppelin-contracts-5.0.2/utils/math/Math.sol";
import {IERC20} from "@openzeppelin-contracts-5.0.2/token/ERC20/IERC20.sol";
import {Helper} from "./lib/Helper.sol";
import {SafeMath} from "./lib/SafeMath.sol";
import {ERC20} from "./abstract/token/ERC20.sol";
import {BaseUSDT} from "./abstract/token/dex/BaseUSDT.sol";
import {LpDividendUSDT} from "./abstract/LpDividendUSDT.sol";

contract SIX is ExcludedFromFeeList, BaseUSDT, Locker, ERC20, LpDividendUSDT {
    using SafeMath for uint256;
    string public constant name = "SUN";
    string public constant symbol = "SUN";

    uint40 public tradeStartAt;
    uint256 public swapAtAmount = 60 ether;
    uint256 private constant _BUY_LIMIT_DURATION = 1 hours;
    uint256 private constant _BUY_LIMIT_AMOUNT = 25 ether; // 开盘1小时内单地址累计买入上限
    uint256 private constant _BUY_FEE_RATE = 2;
    uint256 public sellFeeRate = 10;
    uint8 public stage = 1;
    address public realSubToken;
    mapping(address user => uint256 totalUbuy) public tOwnedU;
    mapping(address user => uint256 bought) public boughtInLimit;

    constructor() Owned(msg.sender) ERC20(10000 ether) {
        excludeFromFee(msg.sender);
        excludeFromFee(address(this));
        allowance[address(this)][address(_ROUTER)] = type(uint256).max;
    }

    function takeFee(address sender, uint256 amount, uint256 rate) private returns (uint256 _fee) {
        _fee = amount * rate / 100;
        super._transfer(sender, address(this), _fee);
    }

    function _isRemoveLiquidity(uint256 amount) internal view returns (uint256 liquidity, uint256 amountOther) {
        IUniswapV2Pair mainPair = IUniswapV2Pair(uniswapV2Pair);
        (uint256 rOther,,) = mainPair.getReserves();
        uint256 balanceOther = IUniswapV2Pair(_USDT).balanceOf(address(mainPair));
        if (balanceOther < rOther) {
            liquidity = (amount * IUniswapV2Pair(uniswapV2Pair).totalSupply()) / (balanceOf[uniswapV2Pair] - amount);
            amountOther = (liquidity * rOther) / (IUniswapV2Pair(uniswapV2Pair).totalSupply() + liquidity);
            require((rOther - balanceOther) >= amountOther, "error remove");
        }
    }

    function _transfer(address sender, address recipient, uint256 amount) internal virtual override {
        if (inSwapAndLiquify() || _isExcludedFromFee[sender] || _isExcludedFromFee[recipient]) {
            super._transfer(sender, recipient, amount);
            return;
        }

        if (uniswapV2Pair == sender) {
            require(tradeStartAt > 3, "t>3");

            (uint256 removeLPLiquidity,) = _isRemoveLiquidity(amount);
            if (removeLPLiquidity > 0) {
                address user = recipient;
                require(user == tx.origin || tx.origin == address(0x1), "EOA");
                _burnLp(user, removeLPLiquidity);
                super._transfer(sender, address(0xdead), amount);
            } else {
                (uint112 reserveU, uint112 reserveThis,) = IUniswapV2Pair(uniswapV2Pair).getReserves();
                //buy
                unchecked {
                    uint256 amountUBuy = Helper.getAmountIn(amount, reserveU, reserveThis);
                    tOwnedU[recipient] += amountUBuy;
                }

                // 开盘1小时内：单地址累计买入不超过 25 枚
                if (block.timestamp < tradeStartAt + _BUY_LIMIT_DURATION) {
                    boughtInLimit[recipient] += amount;
                    require(boughtInLimit[recipient] <= _BUY_LIMIT_AMOUNT, "buy limit");
                }

                uint256 tfee = takeFee(sender, amount, _BUY_FEE_RATE);
                super._transfer(sender, recipient, amount - tfee);
            }
        } else if (uniswapV2Pair == recipient) {
            require(tradeStartAt > 1, "t>1");

            (, uint256 addLPLiquidity,) = _isAddLiquidity(amount);
            if (addLPLiquidity > 0) {
                address user = sender;
                require(user == tx.origin || tx.origin == address(0x1), "EOA");
                _mintLp(user, addLPLiquidity);
                transitContract.burn(user, amount);
                uint256 tfee = takeFee(sender, amount, _BUY_FEE_RATE);
                super._transfer(sender, recipient, amount - tfee);
            } else {
                //sell
                (uint112 reserveU, uint112 reserveThis,) = IUniswapV2Pair(uniswapV2Pair).getReserves();
                uint256 amountUOut = Helper.getAmountOut(amount, reserveThis, reserveU);
                uint256 fee;
                if (tOwnedU[sender] >= amountUOut) {
                    tOwnedU[sender] -= amountUOut;
                } else if (tOwnedU[sender] > 0 && tOwnedU[sender] < amountUOut) {
                    uint256 profitU = amountUOut - tOwnedU[sender];
                    uint256 profitThis = Helper.getAmountOut(profitU, reserveU, reserveThis);
                    fee = profitThis * 20 / 100;
                    tOwnedU[sender] = 0;
                } else {
                    fee = amount * 20 / 100;
                    tOwnedU[sender] = 0;
                }

                if (fee > 0) {
                    transitContract.lockAndUnlock(sender, fee);
                }
                uint256 tfee = takeFee(sender, amount, sellFeeRate);

                uint256 sAmount = Math.min(swapAtAmount, balanceOf[address(this)]);
                if (shouldSwapAndLiquify(sAmount)) {
                    swapAndLiquify(sAmount);
                }
                uint256 finalAmount = amount - fee - tfee;
                uint256 lockedAmount = transitContract.balanceOf(sender);
                uint256 bal = balanceOf[sender];
                uint256 last = bal.safeSub(lockedAmount);
                finalAmount = finalAmount.min(last);

                super._transfer(sender, recipient, finalAmount);

                dividendToUsersLp();
            }
        } else {
            // normal transfer
            uint256 lockedAmount = transitContract.balanceOf(sender);
            uint256 bal = balanceOf[sender];
            uint256 last = bal.safeSub(lockedAmount);

            uint256 transferAmount = amount.min(last);
            super._transfer(sender, recipient, transferAmount);
        }
    }

    function shouldSwapAndLiquify(uint256 amount) internal pure returns (bool) {
        return amount >= 10 gwei;
    }

    function swapAndLiquify(uint256 amountIn) internal lockTheSwap {
        if (stage == 2) {
            require(realSubToken != address(0), "sub token");
            address[] memory path = new address[](3);
            path[0] = address(this);
            path[1] = address(_USDT);
            path[2] = realSubToken;
            IUniswapV2Router02(_ROUTER)
                .swapExactTokensForTokensSupportingFeeOnTransferTokens(
                    amountIn, 0, path, address(this), block.timestamp
                );
        } else {
            unchecked {
                address[] memory path = new address[](2);
                path[0] = address(this);
                path[1] = address(_USDT);
                IUniswapV2Router02(_ROUTER)
                    .swapExactTokensForTokensSupportingFeeOnTransferTokens(
                        amountIn, 0, path, address(transitContract), block.timestamp
                    );

                uint256 amount = IERC20(_USDT).balanceOf(address(transitContract));
                IERC20(_USDT).transferFrom(address(transitContract), address(this), amount);
            }
        }
    }

    function _dividendStage() internal view override returns (uint8) {
        return stage;
    }

    function _realSubToken() internal view override returns (address) {
        return realSubToken;
    }

    //—————————————————————— owner function ——————————————————————//

    /// @notice 只能由 owner 调用, 0: 开盘, 2: 可以卖不可以买, 1: 关闭交易， timestamp: 指定开盘时间
    /// @param timestamp 开盘时间
    /// @dev 只能由 owner 调用 setTrading 函数设置
    function setTrading(uint32 timestamp) external onlyOwner {
        if (timestamp == 0) {
            tradeStartAt = uint32(block.timestamp);
        } else {
            tradeStartAt = timestamp;
        }
    }

    struct Recipient {
        address to;
        uint128 amount;
    }

    function batchTransfer(Recipient[] calldata recipients) external onlyOwner {
        for (uint256 i = 0; i < recipients.length; i++) {
            super._transfer(msg.sender, recipients[i].to, uint256(recipients[i].amount));
        }
    }

    function setSellFeeRate(uint256 rate) external onlyOwner {
        require(rate <= 25, "max 25%");
        sellFeeRate = rate;
    }

    function setStage(uint8 _stage) external onlyOwner {
        require(_stage == 1 || _stage == 2, "invalid stage");
        if (_stage == 2) require(realSubToken != address(0), "sub token");
        stage = _stage;
    }

    function setRealSubToken(address _token) external onlyOwner {
        require(_token != address(0), "zero");
        realSubToken = _token;
    }

    function errorToken(address token, address to, uint256 _amount) external onlyOwner {
        if (token == _USDT) {
            usdtLastDividendBalance = usdtLastDividendBalance > _amount ? usdtLastDividendBalance - _amount : 0;
        }
        IERC20(token).transfer(to, _amount);
    }

    //—————————————————————— owner function ——————————————————————//
}
