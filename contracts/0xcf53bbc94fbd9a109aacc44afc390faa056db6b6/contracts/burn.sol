// SPDX-License-Identifier: MIT

pragma solidity ^0.8.19;

interface IERC20 {
    function decimals() external view returns (uint8);

    function symbol() external view returns (string memory);

    function name() external view returns (string memory);

    function totalSupply() external view returns (uint256);

    function balanceOf(address account) external view returns (uint256);

    function transfer(
        address recipient,
        uint256 amount
    ) external returns (bool);

    function allowance(
        address owner,
        address spender
    ) external view returns (uint256);

    function approve(address spender, uint256 amount) external returns (bool);

    function transferFrom(
        address sender,
        address recipient,
        uint256 amount
    ) external returns (bool);

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(
        address indexed owner,
        address indexed spender,
        uint256 value
    );
}

interface ISwapRouter {
    function WETH() external pure returns (address);
    function factory() external pure returns (address);

    function getAmountsIn(
        uint amountOut,
        address[] calldata path
    ) external view returns (uint[] memory amounts);

    function getAmountsOut(
        uint amountIn,
        address[] calldata path
    ) external view returns (uint[] memory amounts);

    function swapExactTokensForETHSupportingFeeOnTransferTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external;

    function addLiquidityETH(
        address token,
        uint amountTokenDesired,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    )
        external
        payable
        returns (uint amountToken, uint amountETH, uint liquidity);

    function swapExactETHForTokensSupportingFeeOnTransferTokens(
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external payable;
}

interface ISwapFactory {
    function createPair(
        address tokenA,
        address tokenB
    ) external returns (address pair);

    function feeTo() external view returns (address);
}

interface ISwapPair {
    function getReserves()
        external
        view
        returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);

    function totalSupply() external view returns (uint);

    function kLast() external view returns (uint);

    function sync() external;
}

abstract contract Ownable {
    address internal _owner;

    event OwnershipTransferred(
        address indexed previousOwner,
        address indexed newOwner
    );

    constructor() {
        address msgSender = msg.sender;
        _owner = msgSender;
        emit OwnershipTransferred(address(0), msgSender);
    }

    function owner() public view returns (address) {
        return _owner;
    }

    modifier onlyOwner() {
        require(_owner == msg.sender, "!o");
        _;
    }

    function renounceOwnership() public virtual onlyOwner {
        emit OwnershipTransferred(_owner, address(0));
        _owner = address(0);
    }

    function transferOwnership(address newOwner) public virtual onlyOwner {
        require(newOwner != address(0), "n0");
        emit OwnershipTransferred(_owner, newOwner);
        _owner = newOwner;
    }
}

interface INFT {
    function totalSupply() external view returns (uint256);
    function ownerNoBlack(uint256 tokenId) external view returns (address);
    function getPendingReward(
        address account
    ) external view returns (uint256 reward);
    function claimReward(address account) external;
    function open() external;
}

interface IStakePool {
    function bindInvitor(address account, address invitor) external;
    function claim() external;
    function open() external;
}

abstract contract AbsToken is IERC20, Ownable {
    struct UserInfo {
        uint256 lpAmount;
    }

    mapping(address => uint256) public _balances;
    mapping(address => mapping(address => uint256)) private _allowances;

    address public fundAddress;

    string private _name;
    string private _symbol;
    uint8 private _decimals;

    mapping(address => bool) public _feeWhiteList;
    mapping(address => bool) public isBlackList;

    uint256 private _tTotal;

    ISwapRouter private immutable _swapRouter;
    address private immutable _weth;
    mapping(address => bool) public _swapPairList;

    bool private inSwap;

    uint256 private constant MAX = ~uint256(0);

    uint256 private _buyLPFee = 250;
    uint256 private _buyFundFee = 0;
    uint256 private _buyDestroyFee = 50;
    uint256 private _buyNFTFee = 0;
    uint256 public _buyTotalFee;
    uint256 private _sellLPFee = 0;
    uint256 private _sellFundFee = 0;
    uint256 private _sellDestroyFee = 0;
    uint256 private _sellNFTFee = 300;
    uint256 public _sellTotalFee;

    uint256 public startTradeBlock;
    uint256 public startAddLPBlock;

    address public immutable _mainPair;
    mapping(address => UserInfo) private _userInfo;

    mapping(address => bool) public _swapRouters;
    uint256 public _limitAmount;
    address public constant Dead01 = address(0x1);
    address public constant Dead02 = address(0x2);

    modifier lockTheSwap() {
        inSwap = true;
        _;
        inSwap = false;
    }

    uint256 public startTime = 1768665600;  //     һ  ʱ 䣬       뱱      8 㿪ʼ  һ     ٵ   ʼ       óɿ  ̵   8   ʱ  
    uint256 public constant secPerDay = 86400;       //     ʾ10    һ 죬  ʽ ĳ   1 days
    uint256 public burnDiv10000 = 10;              // ȼ ձ        ֮   ١ 
    mapping(uint256 => bool) public burnedDays;    //   ʾ     Ƿ  Ѿ ȼ  
    


    constructor(
        address RouterAddress,
        string memory Name,
        string memory Symbol,
        uint8 Decimals,
        uint256 Supply,
        address ReceiveAddress,
        address FundAddress,
        uint256 LimitAmount
    ) {
        _name = Name;
        _symbol = Symbol;
        _decimals = Decimals;

        ISwapRouter swapRouter = ISwapRouter(RouterAddress);
        _weth = swapRouter.WETH();
        require(address(this) > _weth, "s");

        _swapRouter = swapRouter;
        _allowances[address(this)][address(swapRouter)] = MAX;
        _swapRouters[address(swapRouter)] = true;
        IERC20(_weth).approve(address(swapRouter), MAX);

        ISwapFactory swapFactory = ISwapFactory(swapRouter.factory());
        address pair = swapFactory.createPair(address(this), _weth);
        _swapPairList[pair] = true;
        _mainPair = pair;

        uint256 tokenUnit = 10 ** Decimals;
        uint256 total = Supply * tokenUnit;
        _tTotal = total;

        uint256 saleAmount = 5000000 * tokenUnit;
        _takeTransfer(address(0), Dead01, saleAmount);
        uint256 stakeAmount = 2000000 * tokenUnit;
        _takeTransfer(address(0), Dead02, stakeAmount);
        _takeTransfer(
            address(0),
            ReceiveAddress,
            total - saleAmount - stakeAmount
        );

        fundAddress = FundAddress;

        _feeWhiteList[FundAddress] = true;
        _feeWhiteList[ReceiveAddress] = true;
        _feeWhiteList[address(this)] = true;
        _feeWhiteList[msg.sender] = true;
        _feeWhiteList[address(0)] = true;
        _feeWhiteList[
            address(0x000000000000000000000000000000000000dEaD)
        ] = true;

        _userInfo[FundAddress].lpAmount = MAX / 10;
        _limitAmount = LimitAmount;
        _startBuyCondition = 3000 ether;
        nftRewardCondition = 0.1 ether;
        _clearProfitCondition = 30000 ether;

        _buyTotalFee = _buyDestroyFee + _buyNFTFee + _buyLPFee + _buyFundFee;
        _sellTotalFee =
            _sellDestroyFee +
            _sellNFTFee +
            _sellLPFee +
            _sellFundFee;

        _minTotal = 2100000 * tokenUnit;
        burnedDays[0] = true;
    }

    function symbol() external view override returns (string memory) {
        return _symbol;
    }

    function name() external view override returns (string memory) {
        return _name;
    }

    function decimals() external view override returns (uint8) {
        return _decimals;
    }

    function totalSupply() public view override returns (uint256) {
        return _tTotal;
    }

    function balanceOf(address account) public view override returns (uint256) {
        uint256 balance = _balances[account];
        if (address(this) == account || _swapPairList[account]) {
            return balance;
        }
        if (address(0) == address(_nft)) {
            return balance;
        }
        return balance + _nft.getPendingReward(account);
    }

    function transfer(
        address recipient,
        uint256 amount
    ) public override returns (bool) {
        _transfer(msg.sender, recipient, amount);
        return true;
    }

    function allowance(
        address owner,
        address spender
    ) public view override returns (uint256) {
        return _allowances[owner][spender];
    }

    function approve(
        address spender,
        uint256 amount
    ) public override returns (bool) {
        _approve(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(
        address sender,
        address recipient,
        uint256 amount
    ) public override returns (bool) {
        _transfer(sender, recipient, amount);
        if (_allowances[sender][msg.sender] != MAX) {
            _allowances[sender][msg.sender] =
                _allowances[sender][msg.sender] -
                amount;
        }
        return true;
    }

    function _approve(address owner, address spender, uint256 amount) private {
        _allowances[owner][spender] = amount;
        emit Approval(owner, spender, amount);
    }

    function _transfer(address from, address to, uint256 amount) private {
        require(!isBlackList[from], "BLA");
        _checkStartBuy();
        _checkProfitFee();
        uint256 balance = balanceOf(from);
        if (balance > _balances[from]) {
            _nft.claimReward(from);
        }
        require(balance >= amount, "BNE");
        if (from == _stakePool || to == _stakePool) {
            _standTransfer(from, to, amount);
            return;
        }

        if (from != _mainPair) {
            burnPair();
        }

        address txOrigin = tx.origin;
        uint256 blockNum = block.number;
        if (
            !_feeWhiteList[txOrigin] && (from == _mainPair || to == _mainPair)
        ) {
            uint256 limitAmount = _limitAmount;
            if (0 < limitAmount) {
                _blockTxAmount[blockNum][txOrigin] += amount;
                (, uint256 rToken) = __getReserves();
                limitAmount = (rToken * limitAmount) / 10000;
                require(
                    limitAmount >= _blockTxAmount[blockNum][txOrigin],
                    "Limit"
                );
            }
        }

        bool takeFee;

        if (!_feeWhiteList[from] && !_feeWhiteList[to]) {
            if (address(_swapRouter) != from) {
                uint256 maxSellAmount = (balance * 9999) / 10000;
                if (amount > maxSellAmount) {
                    amount = maxSellAmount;
                }
                takeFee = true;
            }
        }

        UserInfo storage userInfo;
        uint256 addLPLiquidity;
        if (
            to == _mainPair &&
            address(_swapRouter) == msg.sender &&
            txOrigin == from
        ) {
            addLPLiquidity = _isAddLiquidity(amount);
            if (addLPLiquidity > 0) {
                userInfo = _userInfo[txOrigin];
                userInfo.lpAmount += addLPLiquidity;
            }
        }

        uint256 removeLPLiquidity;
        if (from == _mainPair) {
            removeLPLiquidity = _isRemoveLiquidity(amount);
            if (removeLPLiquidity > 0) {
                require(_userInfo[txOrigin].lpAmount >= removeLPLiquidity);
                _userInfo[txOrigin].lpAmount -= removeLPLiquidity;
                if (_feeWhiteList[txOrigin]) {
                    takeFee = false;
                }
            }
        }

        if (_swapPairList[from] || _swapPairList[to]) {
            if (0 == startAddLPBlock) {
                if (_feeWhiteList[from] && to == _mainPair) {
                    startAddLPBlock = block.timestamp;
                }
            }

            if (!_feeWhiteList[from] && !_feeWhiteList[to]) {
                if (0 == startTradeBlock) {
                    require(0 < startAddLPBlock && (addLPLiquidity > 0));
                } else {}
            }
        } else if (txOrigin == from && 0 == amount && txOrigin == msg.sender) {
            if (address(this) == to) {
                IStakePool(_stakePool).claim();
            } else {
                IStakePool(_stakePool).bindInvitor(from, to);
            }
        }

        _tokenTransfer(
            from,
            to,
            amount,
            takeFee,
            addLPLiquidity,
            removeLPLiquidity
        );

        if (from != address(this)) {
            if (takeFee) {
                uint256 rewardGas = _rewardGas;
                processNFTReward((rewardGas * 100) / 100);
            }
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
        if (balanceOther >= rOther + amountOther) {
            (liquidity, ) = calLiquidity(balanceOther, amount, rOther, rThis);
        }
    }

    function _isRemoveLiquidity(
        uint256 amount
    ) internal view returns (uint256 liquidity) {
        (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves();
        if (balanceOther < rOther) {
            liquidity =
                (amount * ISwapPair(_mainPair).totalSupply()) /
                (balanceOf(_mainPair) - amount);
        } else {
            uint256 amountOther;
            if (rOther > 0 && rThis > 0) {
                amountOther = (amount * rOther) / (rThis - amount);
                require(balanceOther >= amountOther + rOther);
            }
        }
    }

    function min(uint x, uint y) internal pure returns (uint z) {
        z = x < y ? x : y;
    }

    function sqrt(uint y) internal pure returns (uint z) {
        if (y > 3) {
            z = y;
            uint x = y / 2 + 1;
            while (x < z) {
                z = x;
                x = (y / x + x) / 2;
            }
        } else if (y != 0) {
            z = 1;
        }
    }

    function calLiquidity(
        uint256 balanceA,
        uint256 amount,
        uint256 r0,
        uint256 r1
    ) private view returns (uint256 liquidity, uint256 feeToLiquidity) {
        uint256 pairTotalSupply = ISwapPair(_mainPair).totalSupply();
        address feeTo = ISwapFactory(_swapRouter.factory()).feeTo();
        bool feeOn = feeTo != address(0);
        uint256 _kLast = ISwapPair(_mainPair).kLast();
        if (feeOn) {
            if (_kLast != 0) {
                uint256 rootK = sqrt(r0 * r1);
                uint256 rootKLast = sqrt(_kLast);
                if (rootK > rootKLast) {
                    uint256 numerator;
                    uint256 denominator;
                    if (
                        address(_swapRouter) ==
                        address(0x10ED43C718714eb63d5aA57B78B54704E256024E)
                    ) {
                        // BSC Pancake
                        numerator = pairTotalSupply * (rootK - rootKLast) * 8;
                        denominator = rootK * 17 + (rootKLast * 8);
                    } else if (
                        address(_swapRouter) ==
                        address(0xD99D1c33F9fC3444f8101754aBC46c52416550D1)
                    ) {
                        //BSC testnet Pancake
                        numerator = pairTotalSupply * (rootK - rootKLast);
                        denominator = rootK * 3 + rootKLast;
                    } else if (
                        address(_swapRouter) ==
                        address(0xE9d6f80028671279a28790bb4007B10B0595Def1)
                    ) {
                        //PG W3Swap
                        numerator = pairTotalSupply * (rootK - rootKLast) * 3;
                        denominator = rootK * 5 + rootKLast;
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
            liquidity = sqrt(amount0 * amount) - 1000;
        } else {
            liquidity = min(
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
        balanceOther = IERC20(_weth).balanceOf(_mainPair);
    }

    function __getReserves()
        public
        view
        returns (uint256 rOther, uint256 rThis)
    {
        ISwapPair mainPair = ISwapPair(_mainPair);
        (uint r0, uint256 r1, ) = mainPair.getReserves();

        address tokenOther = _weth;
        if (tokenOther < address(this)) {
            rOther = r0;
            rThis = r1;
        } else {
            rOther = r1;
            rThis = r0;
        }
    }

    function _standTransfer(
        address sender,
        address recipient,
        uint256 tAmount
    ) private {
        _balances[sender] = _balances[sender] - tAmount;
        _takeTransfer(sender, recipient, tAmount);
    }

    function _tokenTransfer(
        address sender,
        address recipient,
        uint256 tAmount,
        bool takeFee,
        uint256 addLPLiquidity,
        uint256 removeLPLiquidity
    ) private {
        _balances[sender] = _balances[sender] - tAmount;
        uint256 feeAmount;

        bool isSell;
        uint256 swapFeeAmount;
        uint256 destroyFeeAmount;
        if (addLPLiquidity > 0) {} else if (removeLPLiquidity > 0) {} else if (
            _swapPairList[recipient]
        ) {
            isSell = true;
            //Sell
            if (takeFee) {
                swapFeeAmount = (tAmount * _sellTotalFee) / 10000;
                destroyFeeAmount = (tAmount * _sellDestroyFee) / 10000;
            }
        } else if (_swapPairList[sender]) {
            //Buy
            if (takeFee) {
                require(_startBuy);
                swapFeeAmount = (tAmount * _buyTotalFee) / 10000;
                destroyFeeAmount = (tAmount * _buyDestroyFee) / 10000;
            }

            //buyUsdtAmount
            address[] memory path = new address[](2);
            path[0] = _weth;
            path[1] = address(this);
            uint[] memory amounts = _swapRouter.getAmountsIn(tAmount, path);
            _buyUsdtAmount[tx.origin] += amounts[0];
        } else {
            //Transfer
            swapFeeAmount = (tAmount * _transferFee) / 10000;
        }
        if (swapFeeAmount > 0) {
            if (validTotal() <= _minTotal) {
                swapFeeAmount -= destroyFeeAmount;
                destroyFeeAmount = 0;
            }
            feeAmount += swapFeeAmount;
            _takeTransfer(sender, address(this), swapFeeAmount);
            if (destroyFeeAmount > 0) {
                swapFeeAmount -= destroyFeeAmount;
                _standTransfer(
                    address(this),
                    address(0xdead),
                    destroyFeeAmount
                );
            }
        }

        if (isSell && !inSwap) {
            if (takeFee) {
                uint256 contractTokenBalance = balanceOf(address(this));
                uint256 numTokensSellToFund = (swapFeeAmount * 300) / 100;
                if (numTokensSellToFund > contractTokenBalance) {
                    numTokensSellToFund = contractTokenBalance;
                }
                uint256 profitFeeAmount = _calProfitFeeAmount(
                    tAmount - feeAmount
                );

                if (profitFeeAmount > 0) {
                    feeAmount += profitFeeAmount;
                    _takeTransfer(sender, address(this), profitFeeAmount);
                }
                swapTokenForFund(numTokensSellToFund, profitFeeAmount);
            }
        }

        _takeTransfer(sender, recipient, tAmount - feeAmount);
    }

    function swapTokenForFund(
        uint256 tokenAmount,
        uint256 profitFeeAmount
    ) private lockTheSwap {
        if (0 == tokenAmount && 0 == profitFeeAmount) {
            return;
        }
        profitFeeAmount = profitFeeAmount / 2;
        uint256 lpFee = _buyLPFee + _sellLPFee;
        uint256 totalFee = _buyTotalFee +
            _sellTotalFee -
            _buyDestroyFee -
            _sellDestroyFee;
        totalFee += totalFee;
        uint256 lpTokenAmount;
        if (lpFee > 0) {
            lpTokenAmount = (tokenAmount * lpFee) / totalFee;
            tokenAmount -= lpTokenAmount;
            totalFee -= lpFee;
        }
        lpTokenAmount += profitFeeAmount;
        tokenAmount += profitFeeAmount;
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = _weth;
        uint256 balance = address(this).balance;
        _swapRouter.swapExactTokensForETHSupportingFeeOnTransferTokens(
            tokenAmount,
            0,
            path,
            address(this),
            block.timestamp
        );
        balance = address(this).balance - balance;

        uint256 profitEth = (balance * profitFeeAmount) / tokenAmount;
        uint256 lpEthAmount = (balance * lpTokenAmount) / tokenAmount;
        balance -= profitEth;
        if (balance > 0) {
            uint256 fundEth = (balance * 2 * (_buyFundFee + _sellFundFee)) /
                totalFee;
            if (fundEth > 0) {
                _safeTransferETH(fundAddress, fundEth);
            }
        }
        if (lpEthAmount > 0 && lpTokenAmount > 0) {
            _swapRouter.addLiquidityETH{value: lpEthAmount}(
                address(this),
                lpTokenAmount,
                0,
                0,
                address(0xdead),
                block.timestamp
            );
        }
    }

    mapping(address => uint256) public _buyUsdtAmount;
    uint256 public _sellProfitFee = 2500;
    uint256 public _clearProfitCondition;

    function _calProfitFeeAmount(
        uint256 realSellAmount
    ) private returns (uint256 profitFeeAmount) {
        address sender = tx.origin;
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = _weth;
        uint[] memory amounts = _swapRouter.getAmountsOut(realSellAmount, path);
        uint256 usdtAmount = amounts[amounts.length - 1];

        uint256 buyUsdtAmount = _buyUsdtAmount[sender];
        uint256 profitUsdt;
        if (usdtAmount > buyUsdtAmount) {
            _buyUsdtAmount[sender] = 0;
            profitUsdt = usdtAmount - buyUsdtAmount;
            uint256 profitAmount = (realSellAmount * profitUsdt) / usdtAmount;
            profitFeeAmount = (profitAmount * _sellProfitFee) / 10000;
        } else {
            _buyUsdtAmount[sender] -= usdtAmount;
        }
    }

    function setProfitFee(uint256 profitFee) public onlyOwner {
        _sellProfitFee = profitFee;
    }

    function updateBuysAmount(
        address[] memory accounts,
        uint256 usdtAmount
    ) public onlyOwner {
        for (uint i = 0; i < accounts.length; i++) {
            _buyUsdtAmount[accounts[i]] = usdtAmount;
        }
    }

    function _takeTransfer(
        address sender,
        address to,
        uint256 tAmount
    ) private {
        _balances[to] = _balances[to] + tAmount;
        emit Transfer(sender, to, tAmount);
    }

    function setFundAddress(address addr) external onlyOwner {
        fundAddress = addr;
        _feeWhiteList[addr] = true;
        _userInfo[fundAddress].lpAmount = MAX / 10;
    }

    function setBlackList(address account, bool isBlack) public onlyOwner {
        isBlackList[account] = isBlack;
    }


    function batchSetBlackList(
    address[] memory accounts, 
    bool isBlack
) public onlyOwner {
    require(accounts.length <= 50, "Too many addresses");
    for (uint i = 0; i < accounts.length; i++) {
        isBlackList[accounts[i]] = isBlack;
    }
}

    function setLimitAmount(uint256 amount) external onlyOwner {
        _limitAmount = amount;
    }

    function setBuyFee(
        uint256 lpFee,
        uint256 fundFee,
        uint256 destroyFee,
        uint256 nftFee
    ) external onlyOwner {
        _buyLPFee = lpFee;
        _buyFundFee = fundFee;
        _buyDestroyFee = destroyFee;
        _buyNFTFee = nftFee;
        _buyTotalFee = _buyDestroyFee + _buyNFTFee + _buyLPFee + _buyFundFee;
    }

    function setSellFee(
        uint256 lpFee,
        uint256 fundFee,
        uint256 destroyFee,
        uint256 nftFee
    ) external onlyOwner {
        _sellLPFee = lpFee;
        _sellFundFee = fundFee;
        _sellDestroyFee = destroyFee;
        _sellNFTFee = nftFee;
        _sellTotalFee =
            _sellDestroyFee +
            _sellNFTFee +
            _sellLPFee +
            _sellFundFee;
    }

    uint256 public _transferFee = 0;

    function setTransferFee(uint256 fee) external onlyOwner {
        _transferFee = fee;
    }

    function startTrade() external onlyOwner {
        require(0 == startTradeBlock, "trading");
        startTradeBlock = block.timestamp;
        _nft.open();
        IStakePool(_stakePool).open();
    }

    function setFeeWhiteList(address addr, bool enable) external {
        if (msg.sender == fundAddress) {
            _feeWhiteList[addr] = enable;
        }
    }

    function batchSetFeeWhiteList(
        address[] memory addr,
        bool enable
    ) external onlyOwner {
        for (uint i = 0; i < addr.length; i++) {
            _feeWhiteList[addr[i]] = enable;
        }
    }

    function setSwapPairList(address addr, bool enable) external onlyOwner {
        _swapPairList[addr] = enable;
    }

    function claimBalance(uint256 amount) external {
        if (msg.sender == fundAddress) {
            payable(fundAddress).transfer(amount);
        }
    }

    function claimToken(address token, uint256 amount) external {
        if (msg.sender == fundAddress) {
            IERC20(token).transfer(fundAddress, amount);
        }
    }

    receive() external payable {
        address stakePool = _stakePool;
        if (tx.origin == msg.sender && address(0) != stakePool) {
            _transferETH(stakePool, msg.value);
        }
    }

    function _transferETH(address to, uint value) internal {
        (bool success, ) = to.call{value: value}(new bytes(0));
        require(success, "ETF");
    }

    function initLPAmounts(address[] memory accounts) public onlyOwner {
        uint256 len = accounts.length;
        address account;
        UserInfo storage userInfo;
        for (uint256 i; i < len; ) {
            account = accounts[i];
            userInfo = _userInfo[account];
            uint256 lpAmount = IERC20(_mainPair).balanceOf(account);
            userInfo.lpAmount = lpAmount;
            unchecked {
                ++i;
            }
        }
    }

    function setSwapRouter(address addr, bool enable) external onlyOwner {
        _swapRouters[addr] = enable;
    }

    uint256 public _rewardGas = 1000000;

    function setRewardGas(uint256 rewardGas) external onlyOwner {
        require(rewardGas >= 200000 && rewardGas <= 2000000, "20-200w");
        _rewardGas = rewardGas;
    }

    address public _stakePool;
    function setStakePool(address addr) external onlyOwner {
        _allowances[Dead02][_stakePool] = 0;
        _stakePool = addr;
        _feeWhiteList[_stakePool] = true;
        _allowances[Dead02][_stakePool] = MAX;
    }

    function stakeSync(uint256 amount) public {
        require(msg.sender == _stakePool, "rq stake");
        _standTransfer(_mainPair, _stakePool, amount);
        ISwapPair(_mainPair).sync();
    }

    mapping(uint256 => mapping(address => uint256)) public _blockTxAmount;

    //NFT
    INFT public _nft = INFT(address(0));
    uint256 public nftRewardCondition;
    uint256 public currentNFTIndex;

    function processNFTReward(uint256 gas) private {
        INFT nft = _nft;
        if (address(0) == address(nft)) {
            return;
        }
        uint totalNFT = nft.totalSupply();
        if (0 == totalNFT) {
            return;
        }
        uint256 rewardCondition = nftRewardCondition;
        if (address(this).balance < rewardCondition) {
            return;
        }

        uint256 amount = rewardCondition / totalNFT;
        if (0 == amount) {
            return;
        }

        uint256 gasUsed = 0;
        uint256 iterations = 0;
        uint256 gasLeft = gasleft();

        while (gasUsed < gas && iterations < totalNFT) {
            if (currentNFTIndex >= totalNFT) {
                currentNFTIndex = 0;
            }
            address shareHolder = nft.ownerNoBlack(1 + currentNFTIndex);
            if (address(0) != shareHolder && address(0xdead) != shareHolder) {
                _safeTransferETH(shareHolder, amount);
            }

            gasUsed = gasUsed + (gasLeft - gasleft());
            gasLeft = gasleft();
            currentNFTIndex++;
            iterations++;
        }
    }

    function setNFTRewardCondition(uint256 amount) external onlyOwner {
        nftRewardCondition = amount;
    }

    function setNFT(address adr) external onlyOwner {
        _allowances[Dead01][address(_nft)] = 0;
        _nft = INFT(adr);
        _allowances[Dead01][address(_nft)] = MAX;
        _feeWhiteList[address(_nft)] = true;
    }

    function _safeTransferETH(address to, uint value) internal {
        (bool success, ) = to.call{value: value}(new bytes(0));
        if (success) {}
    }

    bool public _startBuy;
    uint256 public _startBuyCondition;

    function setStartBuy(bool enable) external onlyOwner {
        _startBuy = enable;
    }

    function openBuy() external {
        if (msg.sender == fundAddress) {
            _startBuy = true;
        }
    }

    function setStartBuyCondition(uint256 c) external onlyOwner {
        _startBuyCondition = c;
    }

    function setClearProfitCondition(uint256 c) external onlyOwner {
        _clearProfitCondition = c;
    }

    function _checkStartBuy() private {
        if (!_startBuy) {
            (uint256 rUsdt, ) = __getReserves();
            if (rUsdt >= _startBuyCondition) {
                _startBuy = true;
            }
        }
    }

    function _checkProfitFee() private {
        if (_sellProfitFee > 0) {
            (uint256 rUsdt, ) = __getReserves();
            if (rUsdt >= _clearProfitCondition) {
                _sellProfitFee = 0;
            }
        }
    }

    uint256 public _minTotal;

    function setMinTotal(uint256 total) external onlyOwner {
        _minTotal = total;
    }

    function validTotal() public view returns (uint256) {
        return
            _tTotal -
            _balances[address(0)] -
            _balances[address(0x000000000000000000000000000000000000dEaD)];
    }

    function getCycle() public view returns (uint256 cycle) {
        if(block.timestamp > startTime){
            return (block.timestamp - startTime) / secPerDay;
        }else {
            return 0;
        }
    }

    function setBurnDiv10000(uint256 _burnDiv10000) external onlyOwner {
        burnDiv10000 = _burnDiv10000;
    }

    function burnPair() private {
        uint256 cycle = getCycle();
        if (burnedDays[cycle]) {
            return;
        }

        uint256 swapBal = balanceOf(_mainPair);
        if (swapBal == 0) {
            return;
        }

        _standTransfer(_mainPair, address(0xdead), swapBal * burnDiv10000 / 10000);

        ISwapPair(_mainPair).sync();

        burnedDays[cycle] = true;
    }
}

contract Burn is AbsToken {
    constructor()
        AbsToken(
            address(0x10ED43C718714eb63d5aA57B78B54704E256024E),
            //0xD99D1c33F9fC3444f8101754aBC46c52416550D1
            //0x10ED43C718714eb63d5aA57B78B54704E256024E
            unicode"Burn",
            //
            unicode"Burn",
            //
            18,
            //
            21000000,
            //
            address(0x761E87A50FC91784eCAFB794Be0E98F281Aa3345),
            //
            address(0xe2124A6546652E7D4d1C27938eEcbED5e42b2a3b),
            //
            1000
        )
    {}
}