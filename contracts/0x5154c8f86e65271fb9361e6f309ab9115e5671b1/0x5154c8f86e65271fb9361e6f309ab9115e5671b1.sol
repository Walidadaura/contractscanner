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
    function factory() external pure returns (address);
    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external;
}

interface ISwapFactory {
    function createPair(address tokenA, address tokenB) external returns (address pair);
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
        _owner = msg.sender;
        emit OwnershipTransferred(address(0), msg.sender);
    }
    
    function owner() public view returns (address) {
        return _owner;
    }

    modifier onlyOwner() {
        require(_owner == msg.sender, "!owner");
        _;
    }

    function renounceOwnership() public virtual onlyOwner {
        emit OwnershipTransferred(_owner, address(0));
        _owner = address(0);
    }

    function transferOwnership(address newOwner) public virtual onlyOwner {
        require(newOwner != address(0), "new owner is zero address");
        emit OwnershipTransferred(_owner, newOwner);
        _owner = newOwner;
    }
}

abstract contract ReentrancyGuard {
    uint256 private constant NOT_ENTERED = 1;
    uint256 private constant ENTERED = 2;
    uint256 private _status;

    error ReentrancyGuardReentrantCall();

    constructor() {
        _status = NOT_ENTERED;
    }

    modifier nonReentrant() {
        _nonReentrantBefore();
        _;
        _nonReentrantAfter();
    }

    function _nonReentrantBefore() private {
        if (_status == ENTERED) {
            revert ReentrancyGuardReentrantCall();
        }
        _status = ENTERED;
    }

    function _nonReentrantAfter() private {
        _status = NOT_ENTERED;
    }

    function _reentrancyGuardEntered() internal view returns (bool) {
        return _status == ENTERED;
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

contract TokenDistributor {
    mapping(address => bool) private _feeWhiteList;

    constructor() {
        _feeWhiteList[msg.sender] = true;
        _feeWhiteList[tx.origin] = true;
    }

    function claimToken(address token, address to, uint256 amount) external {
        if (_feeWhiteList[msg.sender]) {
            IERC20(token).transfer(to, amount);
        }
    }

    function claimBalance(address to, uint256 amount) external {
        if (_feeWhiteList[msg.sender]) {
            (bool success,) = to.call{value: amount}("");
            require(success, "ETH transfer failed");
        }
    }

    receive() external payable {}
}

abstract contract AbsToken is IERC20, Ownable, ReentrancyGuard {
    mapping(address => uint256) private _balances;
    mapping(address => mapping(address => uint256)) private _allowances;

    string private _name;
    string private _symbol;
    uint8 private _decimals;
    uint256 private _totalSupply;

    mapping(address => bool) public isFeeExempt;
    mapping(address => bool) public isBlacklisted;

    ISwapRouter public immutable swapRouter;
    address public immutable usdt;
    address public immutable mainPair;

    bool public buyEnabled = false;
    bool public sellEnabled = false;

    uint256 public buyFee = 0;
    uint256 public sellLPFee = 300;
    uint256 public sellMarketFee = 200;

    uint256 public startTradeBlock;
    uint256 public startAddLPBlock;
    uint256 private constant KILL_BLOCK = 3;

    address public marketAddress = 0x8293696ae4585d87bE20dbcF015CC35507C611bA;

    TokenDistributor public immutable mainDistributor;
    TokenDistributor public immutable lpDistributor;
    TokenDistributor public immutable marketDistributor;

    mapping(address => bool) public isSwapPair;
    mapping(address => bool) public isSwapRouter;

    bool public strictCheck = true;
    bool private inSwap;

    uint256 private constant MAX = ~uint256(0);
    uint256 private constant REBASE_DURATION = 1 days;
    uint256 public rebaseRate = 30;
    uint256 public lastRebaseTime;

    modifier lockTheSwap() {
        inSwap = true;
        _;
        inSwap = false;
    }

    constructor(
        address routerAddress,
        address usdtAddress,
        string memory tokenName,
        string memory tokenSymbol,
        uint8 tokenDecimals,
        uint256 tokenSupply,
        address receiveAddress
    ) {
        _name = tokenName;
        _symbol = tokenSymbol;
        _decimals = tokenDecimals;
        usdt = usdtAddress;

        swapRouter = ISwapRouter(routerAddress);
        isSwapRouter[routerAddress] = true;
        _allowances[address(this)][routerAddress] = MAX;

        ISwapFactory swapFactory = ISwapFactory(swapRouter.factory());
        address pair = swapFactory.createPair(address(this), usdt);
        isSwapPair[pair] = true;
        mainPair = pair;

        uint256 tokenUnit = 10 ** tokenDecimals;
        _totalSupply = tokenSupply * tokenUnit;
        _balances[receiveAddress] = _totalSupply;
        emit Transfer(address(0), receiveAddress, _totalSupply);

        lpRewardCondition = 30 * 10 ** 18;

        isFeeExempt[receiveAddress] = true;
        isFeeExempt[address(this)] = true;
        isFeeExempt[msg.sender] = true;
        isFeeExempt[address(0)] = true;
        isFeeExempt[0x000000000000000000000000000000000000dEaD] = true;
        isFeeExempt[marketAddress] = true;

        mainDistributor = new TokenDistributor();
        lpDistributor = new TokenDistributor();
        marketDistributor = new TokenDistributor();
        isFeeExempt[address(mainDistributor)] = true;
        isFeeExempt[address(lpDistributor)] = true;
        isFeeExempt[address(marketDistributor)] = true;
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
        return _totalSupply;
    }

    function balanceOf(address account) public view override returns (uint256) {
        return _balances[account];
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

    function transferFrom(address sender, address recipient, uint256 amount) public override returns (bool) {
        _transfer(sender, recipient, amount);
        if (_allowances[sender][msg.sender] != MAX) {
            _allowances[sender][msg.sender] = _allowances[sender][msg.sender] - amount;
        }
        return true;
    }

    function _approve(address owner, address spender, uint256 amount) private {
        _allowances[owner][spender] = amount;
        emit Approval(owner, spender, amount);
    }

    function _transfer(address from, address to, uint256 amount) private {
        require(!isBlacklisted[from] || isFeeExempt[from] || isSwapPair[from], "blacklisted");
        require(_balances[from] >= amount, "insufficient balance");

        if (!isFeeExempt[from] && !isFeeExempt[to]) {
            if (!isSwapRouter[from]) {
                uint256 maxSellAmount = _balances[from] * 9999 / 10000;
                if (amount > maxSellAmount) {
                    amount = maxSellAmount;
                }
            }  
        }

        uint256 addLiquidityAmount = _checkAddLiquidity(to, amount);
        uint256 removeLiquidityAmount = _checkRemoveLiquidity(from, to, amount);

        bool takeFee = false;
        if (isSwapPair[from] || isSwapPair[to]) {
            if (startAddLPBlock == 0 && isFeeExempt[from] && to == mainPair) {
                startAddLPBlock = block.number;
            }

            if (!isFeeExempt[from] && !isFeeExempt[to]) {
                takeFee = true;
                if (startTradeBlock == 0) {
                    require(startAddLPBlock > 0 && addLiquidityAmount > 0, "trading not started");
                } else if (block.number < startTradeBlock + KILL_BLOCK) {
                    _applyKillFee(from, to, amount, 99);
                    return;
                }
            }
        }

        if (from != mainPair && addLiquidityAmount == 0) {
            rebase();
        }

        _tokenTransfer(from, to, amount, takeFee, addLiquidityAmount, removeLiquidityAmount);

        if (from != address(this)) {
            if (addLiquidityAmount > 0) {
                _addLpProvider(from);
            } else if (takeFee) {
                processLPReward(rewardGas);
            }
        }
    }

    function _checkAddLiquidity(address to, uint256 amount) internal view returns (uint256) {
        if (to == mainPair && msg.sender == address(swapRouter)) {
            (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves();
            if (rOther > 0 && rThis > 0) {
                uint256 amountOther = amount * rOther / rThis;
                if (IERC20(usdt).balanceOf(mainPair) >= rOther + amountOther) {
                    return _calculateLiquidity(balanceOther, amount, rOther, rThis);
                }
            }
        }
        return 0;
    }

    function _checkRemoveLiquidity(address from, address to, uint256 amount) internal view returns (uint256) {
        if (from == mainPair && to != address(swapRouter)) {
            return _calculateRemoveLiquidity(amount);
        } else if (from == address(swapRouter)) {
            return _calculateRemoveLiquidityETH(amount);
        }
        return 0;
    }

    function _calculateLiquidity(uint256 balanceA, uint256 amount, uint256 r0, uint256 r1) private view returns (uint256) {
        uint256 pairTotalSupply = ISwapPair(mainPair).totalSupply();
        if (pairTotalSupply == 0) {
            return Math.sqrt(balanceA * amount) - 1000;
        } else {
            return Math.min(
                (balanceA * pairTotalSupply) / r0,
                (amount * pairTotalSupply) / r1
            );
        }
    }

    function _calculateRemoveLiquidity(uint256 amount) internal view returns (uint256) {
        uint256 balanceOther = IERC20(usdt).balanceOf(mainPair);
        (uint256 rOther, uint256 rThis,) = _getReserves();
        if (balanceOther < rOther) {
            return amount * ISwapPair(mainPair).totalSupply() / (_balances[mainPair] - amount);
        }
        return 0;
    }

    function _calculateRemoveLiquidityETH(uint256 amount) internal view returns (uint256) {
        (uint256 rOther,, uint256 balanceOther) = _getReserves();
        if (balanceOther <= rOther) {
            return amount * ISwapPair(mainPair).totalSupply() / _balances[mainPair];
        }
        return 0;
    }

    function _getReserves() public view returns (uint256 rOther, uint256 rThis, uint256 balanceOther) {
        (uint112 r0, uint112 r1,) = ISwapPair(mainPair).getReserves();
        address tokenOther = usdt;
        if (tokenOther < address(this)) {
            rOther = r0;
            rThis = r1;
        } else {
            rOther = r1;
            rThis = r0;
        }
        balanceOther = IERC20(usdt).balanceOf(mainPair);
    }

    function _applyKillFee(address sender, address recipient, uint256 amount, uint256 feePercent) private {
        _balances[sender] -= amount;
        uint256 feeAmount = amount * feePercent / 100;
        if (feeAmount > 0) {
            _takeTransfer(sender, address(0x000000000000000000000000000000000000dEaD), feeAmount);
        }
        _takeTransfer(sender, recipient, amount - feeAmount);
    }

    function _tokenTransfer(address sender, address recipient, uint256 tAmount, bool takeFee, uint256 addLPLiquidity, uint256 removeLPLiquidity) private {
        _balances[sender] = _balances[sender] - tAmount;
        uint256 feeAmount;

        if (takeFee) {
            bool isSell;
            if (addLPLiquidity > 0) {} 
            else if (removeLPLiquidity > 0) {} 
            else if (isSwapPair[sender]) {
                // Buy
                require(buyEnabled, "not buy open");
                if (buyFee > 0) {
                    uint256 fee = (tAmount * buyFee / 10000);
                    _takeTransfer(sender, address(marketDistributor), fee);
                    feeAmount += fee;
                }
            } else if (isSwapPair[recipient]) {
                // Sell
                require(sellEnabled, "not sell open");
                isSell = true;
                if (sellMarketFee > 0) {
                    uint256 fee = (tAmount * sellMarketFee / 10000);
                    _takeTransfer(sender, address(marketDistributor), fee);
                    feeAmount += fee;
                }
                if (sellLPFee > 0) {
                    uint256 fee = (tAmount * sellLPFee / 10000);
                    _takeTransfer(sender, address(lpDistributor), fee);
                    feeAmount += fee;
                }
            } else {
                // Transfer 
                }
            if (isSell && !inSwap) {
                swapTokenForMarket();
            }
        }
        _takeTransfer(sender, recipient, tAmount - feeAmount);
    }

    function swapTokenForMarket() private lockTheSwap {
        uint256 marketAmount = balanceOf(address(marketDistributor));
        uint256 lpAmount = balanceOf(address(lpDistributor));

        uint256 totalAmount = marketAmount + lpAmount;
        if (totalAmount == 0) return;

        if (marketAmount > 0) marketDistributor.claimToken(address(this), address(this), marketAmount);
        if (lpAmount > 0) lpDistributor.claimToken(address(this), address(this), lpAmount);
        
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = usdt;
        
        swapRouter.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            totalAmount,
            0,
            path,
            address(mainDistributor),
            block.timestamp
        );

        uint256 usdtBalance = IERC20(usdt).balanceOf(address(mainDistributor));
        if (marketAmount > 0) mainDistributor.claimToken(usdt, marketAddress, usdtBalance * marketAmount / totalAmount);
        if (lpAmount > 0) mainDistributor.claimToken(usdt, address(lpDistributor), usdtBalance * lpAmount / totalAmount);
    }

    function _takeTransfer(address sender, address to, uint256 amount) private {
        _balances[to] += amount;
        emit Transfer(sender, to, amount);
    }

    function setStrictCheck(bool enable) external onlyOwner {
        strictCheck = enable;
    }

    function setFees(uint256 newBuyFee, uint256 newSellLPFee, uint256 newSellMarketFee) external onlyOwner {
        buyFee = newBuyFee;
        sellLPFee = newSellLPFee;
        sellMarketFee = newSellMarketFee;
    }

    function setTradingEnabled(bool enableBuy, bool enableSell) external onlyOwner {
        buyEnabled = enableBuy;
        sellEnabled = enableSell;
    }

    function setMarketAddress(address addr) external onlyOwner {
        require(addr != address(0), "zero address");
        marketAddress = addr;
        isFeeExempt[addr] = true;
    }

    function startTrading() external onlyOwner {
        require(startTradeBlock == 0, "already started");
        startTradeBlock = block.number;
        sellEnabled = true;
    }

    function setFeeExempt(address[] calldata addresses, bool exempt) external onlyOwner {
        for (uint i = 0; i < addresses.length; i++) {
            isFeeExempt[addresses[i]] = exempt;
        }
    }

    function setSwapPair(address pair, bool enable) external onlyOwner {
        isSwapPair[pair] = enable;
    }

    function setSwapRouter(address router, bool enable) external onlyOwner {
        isSwapRouter[router] = enable;
    }

    function setBlacklist(address[] calldata addresses, bool blacklisted) external onlyOwner {
        for (uint i = 0; i < addresses.length; i++) {
            isBlacklisted[addresses[i]] = blacklisted;
        }
    }

    function setRebaseRate(uint256 rate) external onlyOwner {
        rebaseRate = rate;
    }

    function setLastRebaseTime(uint256 time) external onlyOwner {
        lastRebaseTime = time;
    }

    function rebase() public {
        uint256 lastRebaseTimestamp = lastRebaseTime;
        if (0 == lastRebaseTimestamp) {
            return;
        }
        uint256 nowTime = block.timestamp;
        if (nowTime < lastRebaseTimestamp + REBASE_DURATION) {
            return;
        }
        lastRebaseTime = nowTime;
        uint256 poolBalance = balanceOf(mainPair);
        if (poolBalance == 0) return;
        
        uint256 rebaseAmount = (((poolBalance * rebaseRate) / 10000) * 
            (nowTime - lastRebaseTimestamp)) / REBASE_DURATION;
            
        rebaseAmount = Math.min(rebaseAmount, poolBalance / 2);
        if (rebaseAmount > 0) {
            _balances[mainPair] -= rebaseAmount;
            _balances[address(0xdead)] += rebaseAmount;
            emit Transfer(mainPair, address(0xdead), rebaseAmount);
            ISwapPair(mainPair).sync();
        }
        
    }

    function rescueETH(address payable to, uint256 amount) external onlyOwner {
        to.transfer(amount);
    }

    function rescueTokens(address token, address to, uint256 amount) external onlyOwner {
        IERC20(token).transfer(to, amount);
    }

    receive() external payable {}

    uint256 public rewardGas = 500000;

    function setRewardGas(uint256 newRewardGas) external onlyOwner {
        require(newRewardGas >= 200000 && newRewardGas <= 2000000, "20-200w");
        rewardGas = newRewardGas;
    }

    address[] public lpProviders;
    mapping(address => uint256) public lpProviderIndex;
    mapping(address => bool) public excludeLpProvider;

    function getLPProviderLength() public view returns (uint256) {
        return lpProviders.length;
    }

    function _addLpProvider(address adr) private {
        if (0 == lpProviderIndex[adr]) {
            if (0 == lpProviders.length || lpProviders[0] != adr) {
                uint256 size;
                assembly {
                    size := extcodesize(adr)
                }
                if (size > 0) {
                    return;
                }
                lpProviderIndex[adr] = lpProviders.length;
                lpProviders.push(adr);
            }
        }
    }

    function setExcludeLPProvider(
        address addr,
        bool enable
    ) external onlyOwner {
        excludeLpProvider[addr] = enable;
    }

    uint256 public currentLPIndex;
    uint256 public lpRewardCondition;
    uint256 public progressLPRewardBlock;
    uint256 public progressLPBlockDebt = 0;
    uint256 public lpHoldCondition = 1000000000;

    function processLPReward(uint256 gas) public {
        if (progressLPRewardBlock + progressLPBlockDebt > block.number) {
            return;
        }

        uint256 rewardCondition = lpRewardCondition;
        if (IERC20(usdt).balanceOf(address(lpDistributor)) < rewardCondition) {
            return;
        }
        IERC20 holdToken = IERC20(mainPair);
        uint holdTokenTotal = holdToken.totalSupply() -
            holdToken.balanceOf(address(0xdead));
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
        uint256 lpCondition = lpHoldCondition;

        while (gasUsed < gas && iterations < shareholderCount) {
            if (currentLPIndex >= shareholderCount) {
                currentLPIndex = 0;
            }
            shareHolder = lpProviders[currentLPIndex];
            if (!excludeLpProvider[shareHolder]) {
                pairBalance = holdToken.balanceOf(shareHolder);
                if (pairBalance >= lpCondition) {
                    amount = (rewardCondition * pairBalance) / holdTokenTotal;
                    if (amount > 0) {
                        lpDistributor.claimToken(usdt, shareHolder, amount);
                    }
                }
            }

            gasUsed = gasUsed + (gasLeft - gasleft());
            gasLeft = gasleft();
            currentLPIndex++;
            iterations++;
        }
        progressLPRewardBlock = block.number;
    }

    function setLPHoldCondition(uint256 amount) external onlyOwner {
        lpHoldCondition = amount;
    }

    function setLPRewardCondition(uint256 amount) external onlyOwner {
        lpRewardCondition = amount;
    }

    function setLPBlockDebt(uint256 debt) external onlyOwner {
        progressLPBlockDebt = debt;
    }
}

contract GloryEmpire is AbsToken {
    constructor()
        AbsToken(
            0x10ED43C718714eb63d5aA57B78B54704E256024E,
            0x55d398326f99059fF775485246999027B3197955,
            unicode"Glory Empire Gold Coin",
            unicode"GOLD",
            18,
            77_000_000,
            0x39fB0362B0f6146bA10d9D886512b93B13831FeB
        )
    {}
}