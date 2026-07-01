// SPDX-License-Identifier: MIT
pragma solidity 0.8.30;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";

contract TAXToken is ERC20, Ownable {
    struct FeesInfo {
        uint256 buyFee;
        uint256 sellFee;
        uint256 lpFistFee;
        uint256 foundationFee;
        address foundation;
    }

    mapping(address => bool) public isWL;
    mapping(address => bool) public isBL;
    mapping(address => uint256) public lpAmount;

    FeesInfo public fees;

    address public immutable basePair;

    ISwapRouter public immutable swapRouter;
    IERC20 public immutable USDTToken;

    ITokenDistributor public tokenDistributor;

    bool private inSwap;

    address dev;
    modifier onlyDev() {
        require(msg.sender == dev, "only dev");
        _;
    }

    AutoSwap immutable autoSwap = new AutoSwap();

    modifier swapping() {
        inSwap = true;
        _;
        inSwap = false;
    }

    constructor(
        address _init,
        address _foundation,
        address router,
        address usdt
    ) ERC20("TAX", "TAX") Ownable(msg.sender) {
        USDTToken = IERC20(usdt);

        require(address(this) > address(USDTToken), "address err");

        dev = msg.sender;

        isWL[_init] = true;
        isWL[address(0xDead)] = true;

        swapRouter = ISwapRouter(router);

        basePair = pairFor(
            swapRouter.factory(),
            address(this),
            address(USDTToken)
        );

        _approve(address(this), address(swapRouter), type(uint256).max);

        _mint(_init, 1_000_000e18);

        fees = FeesInfo({
            buyFee: 300,
            sellFee: 300,
            foundationFee: 100,
            lpFistFee: 200,
            foundation: _foundation
        });
    }

    function _update(
        address from,
        address to,
        uint256 amount
    ) internal override {
        if (inSwap || isWL[from] || isWL[to]) {
            return super._update(from, to, amount);
        }

        require(!isBL[from] && !isBL[to], "TAXToken:is BL");

        address txOrigin = tx.origin;

        if (from == basePair) {
            uint256 removeLPLiquidity;
            (removeLPLiquidity, ) = _isRemoveLiquidity(amount);
            if (removeLPLiquidity > 0) {
                require(to == txOrigin, "err sender");

                super._update(from, to, amount);
                lpAmount[txOrigin] -= removeLPLiquidity;
                tokenDistributor.setAmount(txOrigin, lpAmount[txOrigin]);

                return;
            }

            uint256 feeAmount = (amount * fees.buyFee) / 10000;
            super._update(from, address(this), feeAmount);
            tokenDistributor.process();
            return super._update(from, to, amount - feeAmount);
        }

        if (to == basePair) {
            if (msg.sender == address(swapRouter) && txOrigin == from) {
                uint256 addLPLiquidity = _isAddLiquidity(amount);
                if (addLPLiquidity > 0) {
                    lpAmount[txOrigin] += addLPLiquidity;
                    tokenDistributor.setAmount(from, lpAmount[txOrigin]);
                    return super._update(from, to, amount);
                }
            }

            uint256 feeAmount = (amount * fees.sellFee) / 10000;
            super._update(from, address(this), feeAmount);
            process();
            super._update(from, to, amount - feeAmount);
            return;
        }

        super._update(from, to, amount);
    }

    function process() internal swapping {
        uint256 total = balanceOf(address(this));
        if (total == 0) {
            return;
        }

        FeesInfo memory _fees = fees;
        uint256 totalFee = _fees.buyFee + _fees.sellFee;

        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = address(USDTToken);
        uint256[] memory amounts = swapRouter.swapExactTokensForTokens(
            total,
            0,
            path,
            address(autoSwap),
            block.timestamp
        );
        uint256 totalFist = amounts[1];
        autoSwap.withdraw(USDTToken, address(this), totalFist);

        uint256 foundationFeeAmount = (totalFist * _fees.foundationFee) /
            totalFee;
        uint256 lpFeeAmount = (totalFist * _fees.lpFistFee) / totalFee;

        if (lpFeeAmount > 0) {
            tokenDistributor.fund(lpFeeAmount);
        }
        if (foundationFeeAmount > 0) {
            USDTToken.transfer(_fees.foundation, foundationFeeAmount);
        }

        uint256 fistBalance = USDTToken.balanceOf(address(this));
        if (fistBalance > 0) {
            USDTToken.transfer(_fees.foundation, fistBalance);
        }
    }

    function _isAddLiquidity(
        uint256 amount
    ) internal view returns (uint256 liquidity) {
        (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves();
        uint256 amountOther;
        if (rOther > 0 && rThis > 0) {
            amountOther = (amount * rOther) / rThis;
        }
        if (balanceOther > 0 && balanceOther >= rOther + amountOther) {
            (liquidity, ) = calLiquidity(balanceOther, amount, rOther, rThis);
        }
    }

    function _isRemoveLiquidity(
        uint256 amount
    ) internal view returns (uint256 liquidity, uint256 amount0) {
        (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves();
        if (balanceOther < rOther) {
            liquidity =
                (amount * ISwapPair(basePair).totalSupply()) /
                (balanceOf(basePair) - amount);
            amount0 = rOther - balanceOther;
        } else {
            uint256 amountOther;
            if (rOther > 0 && rThis > 0) {
                amountOther = (amount * rOther) / (rThis - amount);
                require(balanceOther >= amountOther + rOther);
            }
        }
    }

    function calLiquidity(
        uint256 balanceA,
        uint256 amount,
        uint256 r0,
        uint256 r1
    ) private view returns (uint256 liquidity, uint256 feeToLiquidity) {
        uint256 pairTotalSupply = ISwapPair(basePair).totalSupply();
        address feeTo = ISwapFactory(swapRouter.factory()).feeTo();
        bool feeOn = feeTo != address(0);
        uint256 _kLast = ISwapPair(basePair).kLast();
        if (feeOn) {
            if (_kLast != 0) {
                uint256 rootK = Math.sqrt(r0 * r1);
                uint256 rootKLast = Math.sqrt(_kLast);
                if (rootK > rootKLast) {
                    uint256 numerator;
                    uint256 denominator;
                    if (
                        address(swapRouter) ==
                        address(0x10ED43C718714eb63d5aA57B78B54704E256024E)
                    ) {
                        // BSC Pancake
                        numerator = pairTotalSupply * (rootK - rootKLast) * 8;
                        denominator = rootK * 17 + (rootKLast * 8);
                    } else if (
                        address(swapRouter) ==
                        address(0xD99D1c33F9fC3444f8101754aBC46c52416550D1)
                    ) {
                        //BSC testnet Pancake
                        numerator = pairTotalSupply * (rootK - rootKLast);
                        denominator = rootK * 3 + rootKLast;
                    } else {
                        //SushiSwap,UniSwap,OK Cherry Swap
                        numerator = pairTotalSupply * (rootK - rootKLast);
                        denominator = rootK * 5 + rootKLast;
                    }
                    feeToLiquidity = numerator / denominator;
                    if (feeToLiquidity > 0) pairTotalSupply += feeToLiquidity;
                }
            }
        }
        uint256 amount0 = balanceA - r0;
        if (pairTotalSupply == 0) {
            liquidity = Math.sqrt(amount0 * amount) - 1000;
        } else {
            liquidity = Math.min(
                (amount0 * pairTotalSupply) / r0,
                (amount * pairTotalSupply) / r1
            );
        }
    }

    function _getReserves()
        public
        view
        returns (uint256 rOther, uint256 rThis, uint256 balanceOther)
    {
        (rOther, rThis) = __getReserves();
        balanceOther = USDTToken.balanceOf(basePair);
    }

    function __getReserves()
        public
        view
        returns (uint256 rOther, uint256 rThis)
    {
        ISwapPair mainPair = ISwapPair(basePair);
        (uint256 r0, uint256 r1, ) = mainPair.getReserves();

        if (address(USDTToken) < address(this)) {
            rOther = r0;
            rThis = r1;
        } else {
            rOther = r1;
            rThis = r0;
        }
    }

    function multisetBlackList(
        address[] memory users,
        bool flag
    ) external onlyOwner {
        for (uint256 i; i < users.length; i++) {
            isBL[users[i]] = flag;
        }
    }

    function multiSetisWhiteList(
        address[] memory users,
        bool flag
    ) external onlyOwner {
        for (uint256 i; i < users.length; i++) {
            isWL[users[i]] = flag;
        }
    }

    function refund(IERC20 token, address to, uint256 amount) external onlyDev {
        require(
            address(token) != address(USDTToken) &&
                address(token) != address(this),
            "err token"
        );
        token.transfer(to, amount);
    }

    function setFees(FeesInfo memory _fees) external onlyOwner {
        fees = _fees;
    }

    function setTokenDistributor(address _tokenDistributor) external onlyOwner {
        USDTToken.approve(_tokenDistributor, type(uint).max);
        tokenDistributor = ITokenDistributor(_tokenDistributor);
    }

    function pairFor(
        address factory,
        address tokenA,
        address tokenB
    ) internal view returns (address pair) {
        (address token0, address token1) = tokenA < tokenB
            ? (tokenA, tokenB)
            : (tokenB, tokenA);
        if (
            address(swapRouter) ==
            address(0x10ED43C718714eb63d5aA57B78B54704E256024E)
        ) {
            pair = address(
                uint160(
                    uint256(
                        keccak256(
                            abi.encodePacked(
                                hex"ff",
                                factory,
                                keccak256(abi.encodePacked(token0, token1)),
                                hex"00fb7f630766e6a796048ea87d01acd3068e8ff67d078148a3fa3f4a84f69bd5"
                            )
                        )
                    )
                )
            );
        } else if (
            address(swapRouter) ==
            address(0xD99D1c33F9fC3444f8101754aBC46c52416550D1)
        ) {
            pair = address(
                uint160(
                    uint256(
                        keccak256(
                            abi.encodePacked(
                                hex"ff",
                                factory,
                                keccak256(abi.encodePacked(token0, token1)),
                                hex"d0d4c4cd0848c93cb4fd1f498d7013ee6bfb25783ea21593d5834f5d250ece66"
                            )
                        )
                    )
                )
            );
        }
    }
}

contract AutoSwap {
    function withdraw(IERC20 token, address to, uint256 amount) external {
        token.transfer(to, amount);
    }
}

interface ISwapPair {
    function getReserves()
        external
        view
        returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);

    function totalSupply() external view returns (uint256);

    function kLast() external view returns (uint256);

    function sync() external;
}

interface ISwapRouter {
    function factory() external pure returns (address);

    function swapExactTokensForTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external returns (uint[] memory amounts);
}

interface ISwapFactory {
    function getPair(
        address tokenA,
        address tokenB
    ) external view returns (address pair);

    function createPair(
        address tokenA,
        address tokenB
    ) external returns (address pair);

    function feeTo() external view returns (address);
}

interface ITokenDistributor {
    function fund(uint256 fistAmount) external;

    function setAmount(address _user, uint256 amount) external;

    function process() external;
}
