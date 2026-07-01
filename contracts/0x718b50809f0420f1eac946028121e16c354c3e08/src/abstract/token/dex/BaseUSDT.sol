// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {IUniswapV2Factory} from "@uniswap-v2-core-1.0.1/contracts/interfaces/IUniswapV2Factory.sol";
import {IERC20} from "@openzeppelin-contracts-5.0.2/token/ERC20/IERC20.sol";
import {_USDT, _FACTORY, _ROUTER} from "../constant.sol";
import {IUniswapV2Pair} from "@uniswap-v2-core-1.0.1/contracts/interfaces/IUniswapV2Pair.sol";
import {SafeMath} from "../../../lib/SafeMath.sol";
import {Owned} from "solmate-6.8.0/src/auth/Owned.sol";
import {LpSubToken} from "../LpSubToken.sol";

contract Distributor is Owned {
    using SafeMath for uint256;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    string public constant name = unicode"🔒SUN";
    string public constant symbol = unicode"🔒SUN";
    uint8 public constant decimals = 18;

    uint256 public totalSupply; // 全网总锁仓
    mapping(address => uint256) public balanceOf; // 个人总锁仓

    address public immutable admin;

    uint256 private constant _UNLOCK_BATCH = 10; // 每次解冻地址个数上限
    uint256 private constant _UNLOCK_RATE = 5; // 每地址解冻本次锁仓量的 5%
    address[] public lockedList; // 按锁仓顺序追加（不去重）
    uint256 public unlockCursor; // 下一轮解冻起始下标

    constructor(address _owner) Owned(_owner) {
        IERC20(_USDT).approve(msg.sender, type(uint256).max);
        admin = msg.sender;
    }

    function mint(address to, uint256 amount) external {
        require(admin == msg.sender || owner == msg.sender, "not allow");
        unchecked {
            totalSupply += amount;
            balanceOf[to] += amount;
        }
        emit Transfer(address(0), to, amount);
    }

    function burn(address from, uint256 amount) external {
        require(admin == msg.sender || owner == msg.sender, "not allow");
        unchecked {
            totalSupply = totalSupply.safeSub(amount);
            balanceOf[from] = balanceOf[from].safeSub(amount);
        }

        emit Transfer(from, address(0), amount);
    }

    /// @dev 给 sender 锁仓 fee；同时从游标起解冻最多 10 个地址各 fee 的 5%，归 0 者 swap-pop 删除
    function lockAndUnlock(address sender, uint256 fee) external {
        require(admin == msg.sender || owner == msg.sender, "not allow");

        uint256 unlockEach = fee * _UNLOCK_RATE / 100;
        uint256 len = lockedList.length;
        if (unlockEach > 0 && len > 0) {
            uint256 i = unlockCursor;
            if (i >= len) i = 0;
            uint256 processed = 0;
            while (processed < _UNLOCK_BATCH && i < len) {
                address u = lockedList[i];
                uint256 b = balanceOf[u];
                uint256 dec = b < unlockEach ? b : unlockEach; // 实际解冻量
                if (dec > 0) {
                    balanceOf[u] = b - dec;
                    totalSupply = totalSupply.safeSub(dec); // 按实际量扣，避免漂移
                    emit Transfer(u, address(0), dec);
                }
                processed++;
                if (balanceOf[u] == 0) {
                    uint256 last = len - 1;
                    if (i != last) lockedList[i] = lockedList[last]; // 尾部填坑
                    lockedList.pop();
                    len = last; // 收缩
                }
                i++; // 前进游标（填进坑的尾部地址留待下一轮 cycle 处理）
            }
            unlockCursor = i >= len ? 0 : i;
        }

        unchecked {
            totalSupply += fee;
            balanceOf[sender] += fee;
        }
        lockedList.push(sender); // 本次锁仓地址追加到末尾（本轮不解冻自己）
        emit Transfer(address(0), sender, fee);
    }

    function listLength() external view returns (uint256 len) {
        len = lockedList.length;
    }
}

library UNIMath {
    function min(uint256 x, uint256 y) internal pure returns (uint256 z) {
        z = x < y ? x : y;
    }

    function sqrt(uint256 y) internal pure returns (uint256 z) {
        if (y > 3) {
            z = y;
            uint256 x = y / 2 + 1;
            while (x < z) {
                z = x;
                x = (y / x + x) / 2;
            }
        } else if (y != 0) {
            z = 1;
        }
    }
}

abstract contract BaseUSDT {
    address public immutable uniswapV2Pair;
    Distributor public immutable transitContract;
    LpSubToken public immutable lpSubToken;

    constructor() {
        require(_USDT < address(this), "vd"); // 确保 uniswapV2Pair 的 token0 是 USDT， token1 是 address(this)
        uniswapV2Pair = IUniswapV2Factory(_FACTORY).createPair(address(this), _USDT);
        transitContract = new Distributor(msg.sender);
        lpSubToken = new LpSubToken(address(this));
    }

    function _isAddLiquidity(uint256 tokenAmount)
        internal
        view
        returns (bool isAdd, uint256 liquidity, uint256 amountOther)
    {
        IUniswapV2Pair mainPair = IUniswapV2Pair(uniswapV2Pair);
        (uint256 rUSDT, uint256 rThis,) = mainPair.getReserves();
        uint256 babalanceUSDT = IUniswapV2Pair(_USDT).balanceOf(address(mainPair));
        if (rUSDT > 0 && rThis > 0 && msg.sender == _ROUTER) {
            uint256 amountUSDT = tokenAmount * rUSDT / rThis;
            isAdd = babalanceUSDT >= rUSDT + amountUSDT;
            if (isAdd) {
                amountOther = amountUSDT;
                (liquidity,) = calLiquidity(uniswapV2Pair, babalanceUSDT, tokenAmount, rUSDT, rThis);
            }
        }
    }

    function calLiquidity(address pair, uint256 balanceA, uint256 amount, uint256 r0, uint256 r1)
        private
        view
        returns (uint256 liquidity, uint256 feeToLiquidity)
    {
        uint256 pairTotalSupply = IUniswapV2Pair(pair).totalSupply();
        address feeTo = IUniswapV2Factory(_FACTORY).feeTo();
        bool feeOn = feeTo != address(0);
        uint256 _kLast = IUniswapV2Pair(pair).kLast();
        if (feeOn) {
            if (_kLast != 0) {
                uint256 rootK = UNIMath.sqrt(r0 * r1);
                uint256 rootKLast = UNIMath.sqrt(_kLast);
                if (rootK > rootKLast) {
                    uint256 numerator = pairTotalSupply * (rootK - rootKLast) * 8;
                    uint256 denominator = (rootK * 17) + (rootKLast * 8);
                    feeToLiquidity = numerator / denominator;
                    if (feeToLiquidity > 0) pairTotalSupply += feeToLiquidity;
                }
            }
        }
        uint256 amount0 = balanceA - r0;
        if (pairTotalSupply == 0) {
            if (amount0 > 0) {
                liquidity = UNIMath.sqrt(amount0 * amount) - 1000;
            }
        } else {
            liquidity = UNIMath.min((amount0 * pairTotalSupply) / r0, (amount * pairTotalSupply) / r1);
        }
    }
}
