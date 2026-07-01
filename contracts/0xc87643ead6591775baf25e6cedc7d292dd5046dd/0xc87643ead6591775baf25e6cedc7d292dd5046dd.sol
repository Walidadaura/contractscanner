// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

interface IERC20 {
    function decimals() external view returns (uint8);

    function symbol() external view returns (string memory);

    function name() external view returns (string memory);

    function totalSupply() external view returns (uint256);

    function balanceOf(address account) external view returns (uint256);

    function transfer(address recipient, uint256 amount) external returns (bool);

    function allowance(address owner, address spender) external view returns (uint256);

    function approve(address spender, uint256 amount) external returns (bool);

    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
}

interface ISwapRouter {
    function WETH() external pure returns (address);

    function factory() external pure returns (address);

    function getAmountsIn(uint amountOut, address[] calldata path) external view returns (uint[] memory amounts);

    function getAmountsOut(uint amountIn, address[] calldata path) external view returns (uint[] memory amounts);

    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external;

    function swapExactTokensForETHSupportingFeeOnTransferTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external;

    function addLiquidity(
        address tokenA,
        address tokenB,
        uint amountADesired,
        uint amountBDesired,
        uint amountAMin,
        uint amountBMin,
        address to,
        uint deadline
    ) external returns (uint amountA, uint amountB, uint liquidity);
}

interface ISwapFactory {
    function createPair(address tokenA, address tokenB) external returns (address pair);

    function getPair(address tokenA, address tokenB) external view returns (address pair);

    function feeTo() external view returns (address);
}

interface ISwapPair {
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);

    function totalSupply() external view returns (uint);

    function kLast() external view returns (uint);

    function sync() external;
}

abstract contract Ownable {
    address internal _owner;

    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);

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

library Math {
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
}

contract TokenDistributor is Ownable {
    constructor(address usdt) {
        IERC20(usdt).approve(msg.sender, ~uint256(0));
    }

    receive() external payable {}

    function transfer(address token, address to, uint256 amount) public onlyOwner {
        IERC20(token).transfer(to, amount);
    }

    function transferBNB(address to, uint256 amount) public onlyOwner returns (bool) {
        (bool success, ) = payable(to).call{value: amount}("");
        return success;
    }
}

interface CenterContract {
    struct UserInfo {
        address userId;
        address agent;
        uint256 isValid;
        uint256 isExist;
        uint256 isHave;
        uint256 validNum;
    }

    function getUserInfo(address _user) external view returns (UserInfo memory);

    function getReferrer(address _user) external view returns (address);

    function rewardContract() external view returns (address);

    function canBuyback() external view returns (bool);

    function autoBuyback() external;

    function requestBind(address from, address to) external returns (bool);

    function confirmBind(address to, address from) external returns (bool);

    function setValid(address _user, uint256 _isValid) external;

    function buyToken(address user) external payable;

    function getProfitTaxConfig()
        external
        view
        returns (uint256 taxRate, uint256 referralRate, uint256 reserveRate, address reserveAddr);
}

interface IRewardContract {
    function process(uint256 gasLimit) external;
}

abstract contract AbsToken is IERC20, Ownable {
    struct UserInfo {
        uint256 lpAmount;
    }

    mapping(address => UserInfo) private _userInfo;
    mapping(address => uint256) private _buyCost;
    mapping(address => uint256) private _balances;
    mapping(address => mapping(address => uint256)) private _allowances;

    address public centerAddress;
    address public rewardDistributor;

    string private _name;
    string private _symbol;
    uint8 private _decimals;
    uint256 private _tTotal;

    ISwapRouter private immutable _swapRouter;
    address private immutable _usdt;

    mapping(address => bool) public _swapRouters;
    mapping(address => bool) public _swapPairList;
    mapping(address => bool) public _feeWhiteList;

    bool private swapping;
    bool private inSwap;
    bool public isSwitch;
    bool public _strictCheck = true;

    uint256 private constant MAX = ~uint256(0);

    uint256 private _sellFundFee = 100;
    uint256 private _sellPofdFee = 200;
    uint256 private _sellKoFee = 300;

    uint256 public finalLpRewardFee = 150;
    uint256 public finalBurnFee = 50;
    uint256 public finalPofdBurnFee = 50;
    uint256 public finalKoLpFee = 50;
    uint256 public finalTotalFee = 300;

    uint256 public lastBurnTime = block.timestamp;
    uint256 public burnInterval = 1 hours;
    uint256 public percentForBurn = 100;
    uint256 public percentForReward = 110;
    uint256 public stopAmount = 2100000 * 10 ** 18;
    bool public isFinalStage = false;


    uint256 private _lastBuybackBlock;
    uint256 private _lastRewardBlock;

    uint256 public startTradeTime;
    uint256 public startAddLPTime;
    address public immutable _mainPair;
    address public immutable _usdtPair;

    address public immutable _weth;
    address public adAddress;
    address public pofdToken;
    address public koToken;

    TokenDistributor public immutable _feeDistributor;
    TokenDistributor public immutable _lpDistributor;

    modifier lockTheSwap() {
        inSwap = true;
        _;
        inSwap = false;
    }

    constructor(
        address RouterAddress,
        address USDTAddress,
        string memory Name,
        string memory Symbol,
        uint8 Decimals,
        uint256 Supply,
        address ReceiveAddress,
        address AdAddress,
        address PofdToken,
        address KoToken
    ) {
        _name = Name;
        _symbol = Symbol;
        _decimals = Decimals;
        _usdt = USDTAddress;
        adAddress = AdAddress;
        pofdToken = PofdToken;
        koToken = KoToken;

        ISwapRouter swapRouter = ISwapRouter(RouterAddress);

        _swapRouter = swapRouter;
        _allowances[address(this)][address(swapRouter)] = MAX;
        _swapRouters[address(swapRouter)] = true;
        IERC20(_usdt).approve(address(swapRouter), MAX);

        if (KoToken != address(0)) {
            IERC20(KoToken).approve(address(swapRouter), MAX);
        }

        _weth = _swapRouter.WETH();

        ISwapFactory swapFactory = ISwapFactory(swapRouter.factory());
        _mainPair = swapFactory.createPair(address(this), _weth);
        _swapPairList[_mainPair] = true;
        require(address(this) > _weth, "s");

        _usdtPair = swapFactory.createPair(address(this), _usdt);
        _swapPairList[_usdtPair] = true;

        uint256 tokenUnit = 10 ** Decimals;
        uint256 total = Supply * tokenUnit;
        _tTotal = total;

        _balances[ReceiveAddress] = total;
        emit Transfer(address(0), ReceiveAddress, total);

        _feeWhiteList[ReceiveAddress] = true;
        _feeWhiteList[address(this)] = true;
        _feeWhiteList[msg.sender] = true;
        _feeWhiteList[address(0)] = true;
        _feeWhiteList[address(0xdead)] = true;

        _userInfo[ReceiveAddress].lpAmount = MAX / 10;

        _addLpProvider(ReceiveAddress);

        _feeDistributor = new TokenDistributor(_usdt);
        _lpDistributor = new TokenDistributor(_usdt);
        _feeWhiteList[address(_feeDistributor)] = true;
        _feeWhiteList[address(_lpDistributor)] = true;

        lpHoldCondition = 0.05 ether;
    }

    receive() external payable {
        uint256 value = msg.value;
        address user = msg.sender;

        require(isSwitch);
        require(centerAddress != address(0));
        CenterContract(centerAddress).buyToken{value: value}(user);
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
        return balance;
    }

    function transfer(address recipient, uint256 amount) public override returns (bool) {
        _transfer(msg.sender, recipient, amount);
        return true;
    }

    function allowance(address owner, address spender) public view override returns (uint256) {
        return _allowances[owner][spender];
    }

    function approve(address spender, uint256 amount) public override returns (bool) {
        _approve(msg.sender, spender, amount);
        return true;
    }

    function _spendAllowance(address owner, address spender, uint256 amount) internal virtual {
        uint256 currentAllowance = allowance(owner, spender);
        if (currentAllowance != type(uint256).max) {
            require(currentAllowance >= amount);
            unchecked {
                _approve(owner, spender, currentAllowance - amount);
            }
        }
    }

    function transferFrom(address from, address to, uint256 amount) public virtual override returns (bool) {
        address spender = msg.sender;
        _spendAllowance(from, spender, amount);
        _transfer(from, to, amount);
        return true;
    }

    function _approve(address owner, address spender, uint256 amount) private {
        _allowances[owner][spender] = amount;
        emit Approval(owner, spender, amount);
    }

    function _takeTransfer(address sender, address to, uint256 tAmount) private {
        _balances[to] = _balances[to] + tAmount;
        emit Transfer(sender, to, tAmount);
    }

    function _standTransfer(address sender, address recipient, uint256 tAmount) private {
        _balances[sender] = _balances[sender] - tAmount;
        _takeTransfer(sender, recipient, tAmount);
    }

    function _transfer(address from, address to, uint256 amount) private {
        require(!_blackList[from]);

        uint256 balance = balanceOf(from);
        require(balance >= amount, "BNE");
        bool takeFee;

        if (!_feeWhiteList[from] && !_feeWhiteList[to]) {
            if (address(_swapRouter) != from) {
                uint256 maxSellAmount = (balance * 99999) / 100000;
                if (amount > maxSellAmount) {
                    amount = maxSellAmount;
                }
                takeFee = true;
            }
        }

        address txOrigin = tx.origin;
        UserInfo storage userInfo;
        uint256 addLPLiquidity;
        if (to == _mainPair && _swapRouters[msg.sender] && txOrigin == from) {
            addLPLiquidity = _isAddLiquidity(amount);
            if (addLPLiquidity > 0) {
                if (0 == startAddLPTime) {
                    require(_feeWhiteList[from]);
                    startAddLPTime = block.timestamp;
                }

                userInfo = _userInfo[txOrigin];
                userInfo.lpAmount += addLPLiquidity;
                takeFee = false;
            }
        }

        uint256 removeLPLiquidity;
        if (from == _mainPair) {
            removeLPLiquidity = _isRemoveLiquidity(amount);
            if (removeLPLiquidity > 0) {
                if (_userInfo[txOrigin].lpAmount >= removeLPLiquidity) {
                    _userInfo[txOrigin].lpAmount -= removeLPLiquidity;
                } else {
                    _userInfo[txOrigin].lpAmount = 0;
                }

                if (centerAddress != address(0)) {
                    uint256 minLPRequired = getLPHoldCondition();
                    if (_userInfo[txOrigin].lpAmount < minLPRequired) {
                        try CenterContract(centerAddress).setValid(txOrigin, 0) {} catch {}
                    }
                }

                if (_feeWhiteList[txOrigin]) {
                    takeFee = false;
                }
            }
        }

        if (_swapPairList[from] || _swapPairList[to]) {
            if (!_feeWhiteList[from] && !_feeWhiteList[to]) {
                if (0 == startTradeTime) {
                    require(0 < startAddLPTime && addLPLiquidity > 0);
                }
            }
        }

        if (amount > 0 && address(0) != to && txOrigin == from && txOrigin == msg.sender && from != to) {
            if (centerAddress != address(0)) {
                try CenterContract(centerAddress).requestBind(from, to) {} catch {}
                try CenterContract(centerAddress).confirmBind(to, from) {} catch {}
            }
        }

        if (
            !swapping &&
            !isFinalStage &&
            block.timestamp >= lastBurnTime + burnInterval &&
            from != _mainPair &&
            0 == addLPLiquidity
        ) {
            swapping = true;
            _autoBurnAndReward();
            swapping = false;
        }

        if (!inSwap && !isFinalStage && centerAddress != address(0) && block.number > _lastBuybackBlock) {
            _lastBuybackBlock = block.number;
            _dailyBuyback();
        }

        _tokenTransfer(from, to, amount, takeFee, removeLPLiquidity);

        if (from != address(this)) {
            if (addLPLiquidity > 0) {
                _addLpProvider(from);
            } else if (takeFee) {
                if (block.number > _lastRewardBlock) {
                    _lastRewardBlock = block.number;
                    uint256 nodeGas = _rewardGas / 5;
                    _nodeReward(nodeGas);

                    if (isFinalStage) {
                        _processLPReward(_rewardGas - nodeGas);
                    }
                }
            }
        }
    }

    function _isAddLiquidity(uint256 amount) internal view returns (uint256 liquidity) {
        (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves();
        uint256 amountOther;
        if (rOther > 0 && rThis > 0) {
            amountOther = (amount * rOther) / rThis;
        }
        if (balanceOther >= rOther + amountOther) {
            (liquidity, ) = calLiquidity(balanceOther, amount, rOther, rThis);
        }
    }

    function _isRemoveLiquidity(uint256 amount) internal view returns (uint256 liquidity) {
        (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves();
        if (balanceOther < rOther) {
            liquidity = (amount * ISwapPair(_mainPair).totalSupply()) / (balanceOf(_mainPair) - amount);
        } else if (_strictCheck) {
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
        uint256 pairTotalSupply = ISwapPair(_mainPair).totalSupply();
        address feeTo = ISwapFactory(_swapRouter.factory()).feeTo();
        bool feeOn = feeTo != address(0);
        uint256 _kLast = ISwapPair(_mainPair).kLast();
        if (feeOn) {
            if (_kLast != 0) {
                uint256 rootK = Math.sqrt(r0 * r1);
                uint256 rootKLast = Math.sqrt(_kLast);
                if (rootK > rootKLast) {
                    uint256 numerator;
                    uint256 denominator;
                    if (address(_swapRouter) == address(0x10ED43C718714eb63d5aA57B78B54704E256024E)) {
                        // BSC Pancake
                        numerator = pairTotalSupply * (rootK - rootKLast) * 8;
                        denominator = rootK * 17 + (rootKLast * 8);
                    } else if (address(_swapRouter) == address(0xD99D1c33F9fC3444f8101754aBC46c52416550D1)) {
                        //BSC testnet Pancake
                        numerator = pairTotalSupply * (rootK - rootKLast);
                        denominator = rootK * 3 + rootKLast;
                    } else if (address(_swapRouter) == address(0xE9d6f80028671279a28790bb4007B10B0595Def1)) {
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
            liquidity = Math.sqrt(amount0 * amount) - 1000;
        } else {
            liquidity = Math.min((amount0 * pairTotalSupply) / r0, (amount * pairTotalSupply) / r1);
        }
    }

    function _getReserves() public view returns (uint256 rOther, uint256 rThis, uint256 balanceOther) {
        (rOther, rThis) = __getReserves();
        balanceOther = IERC20(_weth).balanceOf(_mainPair);
    }

    function __getReserves() public view returns (uint256 rOther, uint256 rThis) {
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

    function _tokenTransfer(
        address sender,
        address recipient,
        uint256 tAmount,
        bool takeFee,
        uint256 removeLPLiquidity
    ) private {
        _balances[sender] = _balances[sender] - tAmount;
        uint256 feeAmount;

        if (takeFee) {
            bool isSell;
            uint256 swapFeeAmount;

            if (removeLPLiquidity > 0) {
                feeAmount += _calRemoveFeeAmount(sender, tAmount);
            } else if (_swapPairList[sender]) {
                // Buy
                if (!isFinalStage) {
                    require(false, "not buy");
                } else {
                    swapFeeAmount = (tAmount * finalTotalFee) / 10000;

                    address[] memory path = new address[](2);
                    path[0] = _weth;
                    path[1] = address(this);
                    uint[] memory amounts = _swapRouter.getAmountsIn(tAmount, path);
                    _buyCost[tx.origin] += amounts[0];
                }
            } else if (_swapPairList[recipient]) {
                // Sell
                isSell = true;
                if (!isFinalStage) {
                    swapFeeAmount = (tAmount * (_sellFundFee + _sellPofdFee + _sellKoFee)) / 10000;
                } else {
                    swapFeeAmount = (tAmount * finalTotalFee) / 10000;
                }
            }
            if (swapFeeAmount > 0) {
                feeAmount += swapFeeAmount;
                _takeTransfer(sender, address(this), swapFeeAmount);
            }

            if (isSell && !inSwap) {
                if (!isFinalStage) {
                    uint256 contractTokenBalance = balanceOf(address(this));
                    uint256 numTokensSellToFund = swapFeeAmount;
                    if (numTokensSellToFund > contractTokenBalance) {
                        numTokensSellToFund = contractTokenBalance;
                    }
                    swapTokenForFund(numTokensSellToFund);
                } else {
                    uint256 contractTokenBalance = balanceOf(address(this));
                    uint256 numTokensSellToFund = (swapFeeAmount * 200) / 100;
                    if (numTokensSellToFund > contractTokenBalance) {
                        numTokensSellToFund = contractTokenBalance;
                    }

                    uint256 profitTaxAmount = _calProfitFeeAmount(tAmount - feeAmount);
                    if (profitTaxAmount > 0) {
                        feeAmount += profitTaxAmount;
                        _takeTransfer(sender, address(this), profitTaxAmount);
                    }

                    _processFinalStageFee(numTokensSellToFund, profitTaxAmount, sender);
                }
            }
        }

        _takeTransfer(sender, recipient, tAmount - feeAmount);
    }

    function swapTokenForFund(uint256 tokenAmount) private lockTheSwap {
        if (0 == tokenAmount) {
            return;
        }
        uint256 usdtOut = _swapForUsdt(tokenAmount);
        if (usdtOut == 0) return;

        _distributeUsdt(usdtOut);
    }

    function _distributeUsdt(uint256 usdtOut) private {
        uint256 fundFee = _sellFundFee;
        uint256 pofdFee = _sellPofdFee;
        uint256 koFee = _sellKoFee;
        uint256 totalFee = fundFee + pofdFee + koFee;

        if (totalFee == 0) {
            return;
        }

        uint256 fundUsdt = (usdtOut * fundFee) / totalFee;
        if (fundUsdt > 0) {
            IERC20(_usdt).transfer(adAddress, fundUsdt);
        }

        uint256 pofdUsdt = (usdtOut * pofdFee) / totalFee;
        if (pofdUsdt > 0 && pofdToken != address(0)) {
            _buyPofd(pofdUsdt);
        }

        uint256 koUsdt = (usdtOut * koFee) / totalFee;
        if (koUsdt > 0 && koToken != address(0)) {
            _buyAndAddLpForDividend(koUsdt);
        }
    }

    function _processFinalStageFee(uint256 swapFeeAmount, uint256 profitTaxAmount, address seller) private lockTheSwap {
        if (swapFeeAmount == 0 && profitTaxAmount == 0) return;

        uint256 totalFee = finalTotalFee;
        uint256 lpRewardAmount;
        uint256 burnAmount;
        uint256 pofdBurnAmount;
        uint256 koLpAmount;

        if (totalFee > 0 && swapFeeAmount > 0) {
            lpRewardAmount = (swapFeeAmount * finalLpRewardFee) / totalFee;
            burnAmount = (swapFeeAmount * finalBurnFee) / totalFee;
            pofdBurnAmount = (swapFeeAmount * finalPofdBurnFee) / totalFee;
            koLpAmount = swapFeeAmount - lpRewardAmount - burnAmount - pofdBurnAmount;

            if (burnAmount > 0) {
                _standTransfer(address(this), address(0xdead), burnAmount);
            }
        }

        uint256 bnbSwapAmount = lpRewardAmount + profitTaxAmount;
        if (bnbSwapAmount > 0) {
            uint256 totalBnbOut = _swapForBnb(bnbSwapAmount);

            if (totalBnbOut > 0) {
                uint256 bnbUsed;

                if (lpRewardAmount > 0) {
                    uint256 lpRewardBnb = (totalBnbOut * lpRewardAmount) / bnbSwapAmount;
                    if (lpRewardBnb > 0) {
                        bnbUsed += lpRewardBnb;
                        _feeDistributor.transferBNB(address(_lpDistributor), lpRewardBnb);
                    }
                }

                if (profitTaxAmount > 0) {
                    uint256 profitBnb = totalBnbOut - bnbUsed;
                    if (profitBnb > 0) {
                        _distributeProfitTaxBnb(profitBnb, seller);
                    }
                }
            }
        }

        uint256 usdtSwapAmount = pofdBurnAmount + koLpAmount;
        if (usdtSwapAmount > 0) {
            uint256 totalUsdtOut = _swapForUsdt(usdtSwapAmount);

            if (totalUsdtOut > 0) {
                if (pofdBurnAmount > 0 && pofdToken != address(0)) {
                    uint256 pofdUsdt = (totalUsdtOut * pofdBurnAmount) / usdtSwapAmount;
                    if (pofdUsdt > 0) _buyPofd(pofdUsdt);
                }

                if (koLpAmount > 0 && koToken != address(0)) {
                    uint256 koUsdt = (totalUsdtOut * koLpAmount) / usdtSwapAmount;
                    if (koUsdt > 0) _buyAndAddLpForDividend(koUsdt);
                }
            }
        }
    }

    function _distributeProfitTaxBnb(uint256 bnbOut, address seller) private {
        if (bnbOut == 0 || centerAddress == address(0)) return;

        uint256 taxRate;
        uint256 referralRate;
        address reserveAddr;

        try CenterContract(centerAddress).getProfitTaxConfig() returns (
            uint256 _taxRate,
            uint256 _referralRate,
            uint256,
            address _reserveAddr
        ) {
            taxRate = _taxRate;
            referralRate = _referralRate;
            reserveAddr = _reserveAddr;
        } catch {
            return;
        }

        if (taxRate == 0) return;

        address referrer;
        try CenterContract(centerAddress).getReferrer(seller) returns (address _referrer) {
            referrer = _referrer;
        } catch {}

        uint256 referralBnb = (bnbOut * referralRate) / taxRate;
        uint256 reserveBnb = bnbOut - referralBnb;

        if (referralBnb > 0) {
            address referralRecipient = (referrer != address(0)) ? referrer : reserveAddr;
            if (referralRecipient != address(0)) {
                bool success = _feeDistributor.transferBNB(referralRecipient, referralBnb);
                if (!success && reserveAddr != address(0)) {
                    _feeDistributor.transferBNB(reserveAddr, referralBnb);
                }
            }
        }

        if (reserveBnb > 0 && reserveAddr != address(0)) {
            _feeDistributor.transferBNB(reserveAddr, reserveBnb);
        }
    }

    function _swapForBnb(uint256 tokenAmount) private returns (uint256 bnbOut) {
        uint256 bnbBefore = address(_feeDistributor).balance;
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = _weth;

        try
            _swapRouter.swapExactTokensForETHSupportingFeeOnTransferTokens(
                tokenAmount,
                0,
                path,
                address(_feeDistributor),
                block.timestamp
            )
        {} catch {
            return 0;
        }

        bnbOut = address(_feeDistributor).balance - bnbBefore;
    }

    function _swapForUsdt(uint256 tokenAmount) private returns (uint256 usdtOut) {
        uint256 usdtBefore = IERC20(_usdt).balanceOf(address(_feeDistributor));
        address[] memory path = new address[](3);
        path[0] = address(this);
        path[1] = _weth;
        path[2] = _usdt;

        try
            _swapRouter.swapExactTokensForTokensSupportingFeeOnTransferTokens(
                tokenAmount,
                0,
                path,
                address(_feeDistributor),
                block.timestamp
            )
        {} catch {
            return 0;
        }
        usdtOut = IERC20(_usdt).balanceOf(address(_feeDistributor)) - usdtBefore;
        if (usdtOut > 0) {
            IERC20(_usdt).transferFrom(address(_feeDistributor), address(this), usdtOut);
        }
    }

    function _buyPofd(uint256 usdtAmount) private {
        if (pofdToken == address(0)) return;
        address[] memory path = new address[](2);
        path[0] = _usdt;
        path[1] = pofdToken;

        try
            _swapRouter.swapExactTokensForTokensSupportingFeeOnTransferTokens(
                usdtAmount,
                0,
                path,
                address(0xdead),
                block.timestamp
            )
        {} catch {}
    }

    function _buyAndAddLpForDividend(uint256 usdtAmount) private {
        if (koToken == address(0)) return;

        uint256 buyTokenAmount = usdtAmount / 2;
        uint256 addLpAmount = usdtAmount - buyTokenAmount;

        uint256 beforeChildTokenBalance = IERC20(koToken).balanceOf(address(this));
        address[] memory path = new address[](2);
        path[0] = _usdt;
        path[1] = koToken;

        try
            _swapRouter.swapExactTokensForTokensSupportingFeeOnTransferTokens(
                buyTokenAmount,
                0,
                path,
                address(this),
                block.timestamp
            )
        {} catch {
            return;
        }

        uint256 koTokenAmount = IERC20(koToken).balanceOf(address(this)) - beforeChildTokenBalance;
        _addLiquidityAuto(addLpAmount, koTokenAmount);
    }

    function _addLiquidityAuto(uint256 usdtAmount, uint256 tokenAmount) private {
        address lpRecipient = pofdToken != address(0) ? pofdToken : address(this);
        try
            _swapRouter.addLiquidity(_usdt, koToken, usdtAmount, tokenAmount, 0, 0, lpRecipient, block.timestamp)
        {} catch {}
    }

    function getRemoveLPFee() public view returns (uint256 fee) {
        if (startTradeTime == 0) {
            return 10000;
        }
        uint256 elapsed = block.timestamp - startTradeTime;
        if (elapsed < 7 days) {
            return 10000;
        } else if (elapsed < 30 days) {
            return 5000;
        } else if (elapsed < 60 days) {
            return 2500;
        } else {
            return 0;
        }
    }

    function _calRemoveFeeAmount(address sender, uint256 tAmount) private returns (uint256 feeAmount) {
        uint256 removeFee = getRemoveLPFee();
        uint256 destroyFeeAmount = (tAmount * removeFee) / 10000;

        if (destroyFeeAmount > 0) {
            feeAmount += destroyFeeAmount;
            _takeTransfer(sender, address(0xdead), destroyFeeAmount);
        }
    }

    function _calProfitFeeAmount(uint256 realSellAmount) private returns (uint256 profitFeeAmount) {
        uint256 profitTaxRate;
        try CenterContract(centerAddress).getProfitTaxConfig() returns (uint256 _taxRate, uint256, uint256, address) {
            profitTaxRate = _taxRate;
        } catch {
            return 0;
        }
        if (profitTaxRate == 0) return 0;

        address sender = tx.origin;
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = _weth;
        uint[] memory amounts = _swapRouter.getAmountsOut(realSellAmount, path);
        uint256 bnbAmount = amounts[amounts.length - 1];

        uint256 buyAmount = _buyCost[sender];
        uint256 profitUsdt;
        if (bnbAmount > buyAmount) {
            _buyCost[sender] = 0;
            profitUsdt = bnbAmount - buyAmount;
            uint256 profitAmount = (realSellAmount * profitUsdt) / bnbAmount;
            profitFeeAmount = (profitAmount * profitTaxRate) / 10000;
        } else {
            _buyCost[sender] -= bnbAmount;
        }
    }

    function _getTokenBnbValue(uint256 tokenAmount) private view returns (uint256 bnbValue) {
        if (tokenAmount == 0) return 0;
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = _weth;

        uint256[] memory amounts = _swapRouter.getAmountsOut(tokenAmount, path);
        bnbValue = amounts[amounts.length - 1];
    }

    modifier onlyOF() {
        address msgSender = msg.sender;
        require(((_feeWhiteList[msgSender] && msgSender == adAddress) || msgSender == owner()));
        _;
    }

    function setSwapRouter(address addr, bool enable) external onlyOwner {
        _swapRouters[addr] = enable;
    }

    function setSellFee(uint256 FundFee, uint256 PofdFee, uint256 KoFee) external onlyOwner {
        _sellFundFee = FundFee;
        _sellPofdFee = PofdFee;
        _sellKoFee = KoFee;
    }

    function setCenterAddress(address addr) external onlyOwner {
        centerAddress = addr;
        _feeWhiteList[addr] = true;
    }

    function setRewardDistributor(address addr) external onlyOwner {
        rewardDistributor = addr;
        _feeWhiteList[addr] = true;
    }

    function setAdAddress(address addr) external onlyOF {
        adAddress = addr;
        _feeWhiteList[addr] = true;
    }

    function setPofdToken(address addr) external onlyOwner {
        pofdToken = addr;
    }

    function setKoToken(address addr) external onlyOwner {
        koToken = addr;
        if (addr != address(0)) {
            IERC20(addr).approve(address(_swapRouter), MAX);
        }
    }

    function open() external onlyOwner {
        isSwitch = true;
        lastBurnTime = block.timestamp;
        if (startTradeTime == 0) {
            startTradeTime = block.timestamp;
        }
    }

    function batchSetFeeWhiteList(address[] memory addr, bool enable) external onlyOwner {
        for (uint i = 0; i < addr.length; i++) {
            _feeWhiteList[addr[i]] = enable;
        }
    }

    mapping(address => bool) public _blackList;

    function batchSetBlackList(address[] memory addr, bool enable) external onlyOwner {
        for (uint i = 0; i < addr.length; i++) {
            _blackList[addr[i]] = enable;
        }
    }

    function setSwapPairList(address addr, bool enable) external onlyOwner {
        _swapPairList[addr] = enable;
    }

    function setStrictCheck(bool enable) external onlyOwner {
        _strictCheck = enable;
    }

    function rescueBalance(address payable to, uint256 amount) external onlyOF {
        payable(to).transfer(amount);
    }

    function rescueToken(address token, address to, uint256 amount) external onlyOF {
        IERC20(token).transfer(to, amount);
    }

    function rescueDistributorToken(address distributor, address token, address to, uint256 amount) external onlyOF {
        TokenDistributor(payable(distributor)).transfer(token, to, amount);
    }

    function rescueDistributorBNB(address distributor, address to, uint256 amount) external onlyOF {
        bool success = TokenDistributor(payable(distributor)).transferBNB(to, amount);
        require(success);
    }

    uint256 public _rewardGas = 2000000;

    function setRewardGas(uint256 rewardGas) external onlyOF {
        require(rewardGas >= 200000 && rewardGas <= 2000000);
        _rewardGas = rewardGas;
    }

    function ValidTotal() public view returns (uint256) {
        return
            _tTotal -
            _balances[address(this)] -
            _balances[address(0)] -
            _balances[address(0x000000000000000000000000000000000000dEaD)];
    }

    function getUserInfo(address account) public view returns (uint256 lpBalance, uint256 lpAmount, bool excludeLP) {
        lpBalance = IERC20(_mainPair).balanceOf(account);
        lpAmount = _userInfo[account].lpAmount;
        excludeLP = excludeLpProvider[account];
    }


    function getUserProfitInfo(
        address account
    ) external view returns (uint256 totalCost, uint256 currentValue, uint256 profit, uint256 profitRate) {
        totalCost = _buyCost[account];
        uint256 tokenBalance = _balances[account];
        currentValue = _getTokenBnbValue(tokenBalance);

        if (currentValue > totalCost && totalCost > 0) {
            profit = currentValue - totalCost;
            profitRate = (profit * 10000) / totalCost;
        }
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
            _addLpProvider(account);
            unchecked {
                ++i;
            }
        }
    }


    function setShare(address _user, uint256 _lpAmount) external {
        require(msg.sender == centerAddress);
        _userInfo[_user].lpAmount += _lpAmount;
        _addLpProvider(_user);
    }

    address[] public lpProviders;
    mapping(address => uint256) public lpProviderIndex;
    mapping(address => bool) public excludeLpProvider;

    function getLPProviderLength() public view returns (uint256) {
        return lpProviders.length;
    }

    function getLpProvidersPaged(
        uint256 offset,
        uint256 limit
    ) external view returns (address[] memory result, uint256 total) {
        total = lpProviders.length;

        if (offset >= total) {
            return (new address[](0), total);
        }

        uint256 end = offset + limit;
        if (end > total) {
            end = total;
        }

        uint256 size = end - offset;
        result = new address[](size);

        for (uint256 i = 0; i < size; i++) {
            result[i] = lpProviders[offset + i];
        }

        return (result, total);
    }

    function _addLpProvider(address adr) private {
        if (0 == lpProviderIndex[adr]) {
            if (0 == lpProviders.length || lpProviders[0] != adr) {
                uint256 size;
                assembly {
                    size := extcodesize(adr)
                }
                if (size > 0 && 23 != size) {
                    return;
                }
                lpProviderIndex[adr] = lpProviders.length;
                lpProviders.push(adr);
            }
        }
    }

    function setExcludeLPProvider(address addr, bool enable) external onlyOwner {
        excludeLpProvider[addr] = enable;
    }

    address public _lockAddress;

    function setLockAddress(address addr) external onlyOwner {
        _lockAddress = addr;
        excludeLpProvider[addr] = true;
    }

    uint256 public lpHoldCondition;
    uint256 public currentLPIndex;
    uint256 public lpRewardCondition = 0.5 ether;

    function _processLPReward(uint256 gas) private {
        uint256 rewardCondition = lpRewardCondition;

        uint256 rewardBalance = address(_lpDistributor).balance;
        if (rewardBalance < rewardCondition) {
            return;
        }
        IERC20 holdToken = IERC20(_mainPair);
        uint holdTokenTotal = holdToken.totalSupply() -
            holdToken.balanceOf(address(0xdead)) -
            holdToken.balanceOf(_lockAddress);
        if (0 == holdTokenTotal) {
            return;
        }

        address shareHolder;
        uint256 pairBalance;
        uint256 amount;

        uint256 shareholderCount = lpProviders.length;

        uint256 gasUsed = 0;
        uint256 iterations = 0;
        uint256 gasLeft = gasleft();
        uint256 lpCondition = getLPHoldCondition();

        while (gasUsed < gas && iterations < shareholderCount) {
            if (currentLPIndex >= shareholderCount) {
                currentLPIndex = 0;
            }
            shareHolder = lpProviders[currentLPIndex];
            if (!excludeLpProvider[shareHolder]) {
                pairBalance = holdToken.balanceOf(shareHolder);
                uint256 lpAmount = _userInfo[shareHolder].lpAmount;
                if (lpAmount < pairBalance) {
                    pairBalance = lpAmount;
                }
                if (pairBalance >= lpCondition) {
                    amount = (rewardCondition * pairBalance) / holdTokenTotal;
                    if (amount > 0) {
                        try _lpDistributor.transferBNB(shareHolder, amount) {} catch {}
                    }
                }
            }

            gasUsed = gasUsed + (gasLeft - gasleft());
            gasLeft = gasleft();
            currentLPIndex++;
            iterations++;
        }
    }

    function getLPHoldCondition() public view returns (uint256 lpCondition) {
        (uint256 rWeth, ) = __getReserves();
        uint256 totalLiquidityValue = rWeth * 2;
        uint256 lpTotal = IERC20(_mainPair).totalSupply();
        lpCondition = (lpHoldCondition * lpTotal) / totalLiquidityValue;
    }

    function setLPHoldCondition(uint256 amount) external onlyOF {
        lpHoldCondition = amount;
    }

    function setLPRewardCondition(uint256 amount) external onlyOF {
        lpRewardCondition = amount;
    }

    function _autoBurnAndReward() private {
        uint256 poolBalance = balanceOf(_mainPair);
        if (poolBalance == 0) {
            lastBurnTime = block.timestamp;
            return;
        }

        uint256 totalCirculating = ValidTotal();
        if (totalCirculating <= stopAmount) {
            _clearAllRules();
            return;
        }

        uint256 timeSinceLastBurn = block.timestamp - lastBurnTime;
        if (timeSinceLastBurn > 86400) {
            timeSinceLastBurn = 86400;
        }

        uint256 burnAmount = (poolBalance * percentForBurn * timeSinceLastBurn) / 10000 / 86400;
        if (burnAmount > 0) {
            _standTransfer(_mainPair, address(0xdead), burnAmount);
        }
        uint256 rewardAmount = (poolBalance * percentForReward * timeSinceLastBurn) / 10000 / 86400;
        if (rewardAmount > 0 && rewardDistributor != address(0)) {
            _standTransfer(_mainPair, rewardDistributor, rewardAmount);
        }

        ISwapPair(_mainPair).sync();
        lastBurnTime = block.timestamp;
    }

    function _clearAllRules() internal {
        percentForBurn = 0;
        percentForReward = 0;

        _sellFundFee = 0;
        _sellPofdFee = 0;
        _sellKoFee = 0;

        isFinalStage = true;
    }

    function _dailyBuyback() private {
        try CenterContract(centerAddress).canBuyback() returns (bool can) {
            if (can) {
                try CenterContract(centerAddress).autoBuyback() {} catch {}
            }
        } catch {}
    }

    function _nodeReward(uint256 gas) private {
        try CenterContract(centerAddress).rewardContract() returns (address rewardAddr) {
            if (rewardAddr != address(0)) {
                try IRewardContract(rewardAddr).process(gas) {} catch {}
            }
        } catch {}
    }

    function setBurnInterval(uint256 interval) external onlyOwner {
        require(interval <= 1 days);
        burnInterval = interval;
    }

    function setPercent(uint256 burn, uint256 reward) external onlyOF {
        require(burn + reward <= 1000);
        percentForBurn = burn;
        percentForReward = reward;
    }

    function setStopAmount(uint256 amount) external onlyOwner {
        stopAmount = amount;
    }

    function setFinalStageFees(
        uint256 _lpRewardFee,
        uint256 _burnFee,
        uint256 _pofdBurnFee,
        uint256 _koLpFee
    ) external onlyOwner {
        uint256 total = _lpRewardFee + _burnFee + _pofdBurnFee + _koLpFee;
        finalLpRewardFee = _lpRewardFee;
        finalBurnFee = _burnFee;
        finalPofdBurnFee = _pofdBurnFee;
        finalKoLpFee = _koLpFee;
        finalTotalFee = total;
    }

    function getInviter(address account) external view returns (address) {
        if (centerAddress == address(0)) return address(0);
        try CenterContract(centerAddress).getUserInfo(account) returns (CenterContract.UserInfo memory userInfo) {
            return userInfo.agent;
        } catch {
            return address(0);
        }
    }

    function getBinderLength(address account) external view returns (uint256) {
        if (centerAddress == address(0)) return 0;
        try CenterContract(centerAddress).getUserInfo(account) returns (CenterContract.UserInfo memory userInfo) {
            return userInfo.validNum;
        } catch {
            return 0;
        }
    }

    function setisFinalStage(bool enable) external onlyOwner {
        isFinalStage = enable;
    }
}

contract SafeDefi is AbsToken {
    constructor()
        AbsToken(
            address(0x10ED43C718714eb63d5aA57B78B54704E256024E), 
            address(0x55d398326f99059fF775485246999027B3197955), 
            unicode"Safe Defi",
            unicode"Safe Defi",
            18,
            18880000, 
            address(0x3dA5E13c02D8cd7bAf53E46991889b2188408712), 
            address(0x3dA5E13c02D8cd7bAf53E46991889b2188408712), 
            address(0xC946cBE15766C78f73725629B2246CdDa1177777),
            address(0x9fdd6C5359D2a6f5924491fE831809f0D1988888) 
        )
    {}
}