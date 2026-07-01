// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";

interface IUniswapV2Pair {

    function totalSupply() external view returns (uint256);

    function balanceOf(address owner) external view returns (uint256);

    function allowance(address owner, address spender)
    external
    view
    returns (uint256);

    function approve(address spender, uint256 value) external returns (bool);

    function transfer(address to, uint256 value) external returns (bool);

    function transferFrom(
        address from,
        address to,
        uint256 value
    ) external returns (bool);

    function permit(
        address owner,
        address spender,
        uint256 value,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external;

    function factory() external view returns (address);

    function token0() external view returns (address);

    function token1() external view returns (address);

    function getReserves()
    external
    view
    returns (
        uint112 reserve0,
        uint112 reserve1,
        uint32 blockTimestampLast
    );

    function price0CumulativeLast() external view returns (uint256);

    function price1CumulativeLast() external view returns (uint256);

    function kLast() external view returns (uint256);

    function mint(address to) external returns (uint256 liquidity);

    function burn(address to)
    external
    returns (uint256 amount0, uint256 amount1);

    function swap(
        uint256 amount0Out,
        uint256 amount1Out,
        address to,
        bytes calldata data
    ) external;

    function skim(address to) external;

    function sync() external;

    function initialize(address, address) external;
}

interface IUniswapV2Factory {

    function getPair(address tokenA, address tokenB)
    external
    view
    returns (address pair);

    function allPairs(uint256) external view returns (address pair);

    function allPairsLength() external view returns (uint256);

    function createPair(address tokenA, address tokenB)
    external
    returns (address pair);

    function feeTo() external view returns (address);
}

interface IUniswapV2Router01 {
    function factory() external pure returns (address);

    function WETH() external pure returns (address);

    function addLiquidity(
        address tokenA,
        address tokenB,
        uint256 amountADesired,
        uint256 amountBDesired,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    )
    external
    returns (
        uint256 amountA,
        uint256 amountB,
        uint256 liquidity
    );

    function addLiquidityETH(
        address token,
        uint256 amountTokenDesired,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    )
    external
    payable
    returns (
        uint256 amountToken,
        uint256 amountETH,
        uint256 liquidity
    );

    function removeLiquidity(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountA, uint256 amountB);

    function removeLiquidityETH(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline
    ) external returns (uint256 amountToken, uint256 amountETH);

    function removeLiquidityWithPermit(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256 deadline,
        bool approveMax,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (uint256 amountA, uint256 amountB);

    function removeLiquidityETHWithPermit(
        address token,
        uint256 liquidity,
        uint256 amountTokenMin,
        uint256 amountETHMin,
        address to,
        uint256 deadline,
        bool approveMax,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (uint256 amountToken, uint256 amountETH);

    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    function swapTokensForExactTokens(
        uint256 amountOut,
        uint256 amountInMax,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    function swapExactETHForTokens(
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external payable returns (uint256[] memory amounts);

    function swapTokensForExactETH(
        uint256 amountOut,
        uint256 amountInMax,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    function swapExactTokensForETH(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);

    function swapETHForExactTokens(
        uint256 amountOut,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external payable returns (uint256[] memory amounts);

    function getAmountsOut(uint amountIn, address[] calldata path) external view returns (uint[] memory amounts);
}

interface IUniswapV2Router02 is IUniswapV2Router01 {
    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external;
}

library EnumerableSet {
    struct Set {
        bytes32[] _values;
        mapping(bytes32 => uint256) _indexes;
    }

    function _add(Set storage set, bytes32 value) private returns (bool) {
        if (!_contains(set, value)) {
            set._values.push(value);
            set._indexes[value] = set._values.length;
            return true;
        } else {
            return false;
        }
    }

    function _remove(Set storage set, bytes32 value) private returns (bool) {
        uint256 valueIndex = set._indexes[value];

        if (valueIndex != 0) {
            uint256 toDeleteIndex = valueIndex - 1;
            uint256 lastIndex = set._values.length - 1;

            if (lastIndex != toDeleteIndex) {
                bytes32 lastvalue = set._values[lastIndex];
                set._values[toDeleteIndex] = lastvalue;
                set._indexes[lastvalue] = valueIndex;
            }

            set._values.pop();

            delete set._indexes[value];

            return true;
        } else {
            return false;
        }
    }

    function _contains(Set storage set, bytes32 value)
        private
        view
        returns (bool)
    {
        return set._indexes[value] != 0;
    }

    function _length(Set storage set) private view returns (uint256) {
        return set._values.length;
    }

    function _at(Set storage set, uint256 index)
        private
        view
        returns (bytes32)
    {
        return set._values[index];
    }

    function _values(Set storage set) private view returns (bytes32[] memory) {
        return set._values;
    }

    struct AddressSet {
        Set _inner;
    }

    function add(AddressSet storage set, address value)
        internal
        returns (bool)
    {
        return _add(set._inner, bytes32(uint256(uint160(value))));
    }

    function remove(AddressSet storage set, address value)
        internal
        returns (bool)
    {
        return _remove(set._inner, bytes32(uint256(uint160(value))));
    }

    function contains(AddressSet storage set, address value)
        internal
        view
        returns (bool)
    {
        return _contains(set._inner, bytes32(uint256(uint160(value))));
    }

    function length(AddressSet storage set) internal view returns (uint256) {
        return _length(set._inner);
    }

    function at(AddressSet storage set, uint256 index)
        internal
        view
        returns (address)
    {
        return address(uint160(uint256(_at(set._inner, index))));
    }

    function values(AddressSet storage set)
        internal
        view
        returns (address[] memory)
    {
        bytes32[] memory store = _values(set._inner);
        address[] memory result;

        assembly {
            result := store
        }

        return result;
    }
}

contract TokenReceiver {
    constructor(address _father, address reToken) {
        IERC20(reToken).approve(_father, ~uint256(0));
    }
}

contract SOF is Ownable, ERC20 {
    using EnumerableSet for EnumerableSet.AddressSet;
    IUniswapV2Router02 public uniswapV2Router;
    uint256 private constant MAX = ~uint256(0);

    address public _uniswapV2Pair;
    address private router = 0x10ED43C718714eb63d5aA57B78B54704E256024E;
    address private USDT = 0x55d398326f99059fF775485246999027B3197955;    
    address private _destroyAddress = 0x000000000000000000000000000000000000dEaD;

    address public feeAddress = 0xA3854f179aF20e76aF8a7FeAb88FFE25d112EA0a;
    address public feeAddress2 = 0x6557C912977493F422C66c0703B8EB2A2E9226B6;
    address public STAKING;

    mapping(address => bool) public _isPairs;
    mapping(address => bool) public isExcludedFromFees;
    mapping(address => bool) public _blackList;

    uint256 public swapTokensAtAmount = 1e18;
    address public tokenRec;
    uint256 public feeAmount1;
    uint256 public feeAmount2;
    
    constructor(address owner) Ownable(owner) ERC20("SOF", "SOF"){
        require(USDT < address(this),"Token small");

        TokenReceiver _tc = new TokenReceiver(address(this), USDT);
        tokenRec = address(_tc);        

        uniswapV2Router = IUniswapV2Router02(router);        
        _uniswapV2Pair = IUniswapV2Factory(uniswapV2Router.factory()).createPair(address(this), USDT); 
        _isPairs[_uniswapV2Pair] = true;

        _approve(address(this), router, MAX);
        IERC20(USDT).approve(router, MAX);

        isExcludedFromFees[address(this)] = true;
        isExcludedFromFees[owner] = true;
        isExcludedFromFees[tokenRec] = true;

        uint total = 20_000_000 * 1e18;        
        _mint(owner, total);
    }

    function setTokenAdd(uint256 category, address data) public onlyOwner {
        if (category == 1) feeAddress = data;
        if (category == 2) feeAddress2 = data;
        if (category == 3) {
            STAKING = data;
            isExcludedFromFees[STAKING] = true;
        }
    }    

    function setConfig(uint256 category, uint256 data) external onlyOwner {
        if(category == 1) swapTokensAtAmount = data;
    }
    
    function excludeFromFees(address account, bool excluded) public onlyOwner {
        isExcludedFromFees[account] = excluded;
    }
	
    function excludeMultipleAccountsFromFees(address[] calldata accounts, bool excluded) public onlyOwner {
        for (uint256 i = 0; i < accounts.length; i++) {
            isExcludedFromFees[accounts[i]] = excluded;
        }
    }

    function setBlack(address account, bool state) public onlyOwner{
        _blackList[account] = state;
    }

    function setMultipleBlackList(address[] calldata accounts, bool state) public onlyOwner{
        for(uint256 i = 0; i < accounts.length; i++) {
            _blackList[accounts[i]] = state;
        }
    }

    event TranserFeeLog(uint256 amount,uint256 tax);

    function _update(address from, address to, uint256 amount) internal override {

        if(isExcludedFromFees[to] || isExcludedFromFees[from]){
            super._update(from, to, amount);
            return ;
        }

        require(!_blackList[from] && !_blackList[to], "refuse address"); 

        if (!inSwap && 
            _isPairs[to]) 
        {
            if(feeAmount1 >= swapTokensAtAmount){        
                swapTokenForUsdt(feeAmount1, feeAddress);
                feeAmount1 = 0;
            }
            if(feeAmount2 >= swapTokensAtAmount){        
                swapTokenForUsdt(feeAmount2, feeAddress2);
                feeAmount2 = 0;
            }           
        }

        bool isSell;
        uint256 taxAmount;

        if(_isPairs[from]){//buy
            revert("not alw buy");        
        }else if(_isPairs[to]){//sell
            
            isSell = true;                        
            taxAmount = takeFee(from, amount);
            super._update(_uniswapV2Pair, _destroyAddress, amount - taxAmount);
            IUniswapV2Pair(_uniswapV2Pair).sync();            
        }

        emit TranserFeeLog(amount, taxAmount);

        
        if(isSell) {
            _antiFlashloanGuard(from,to,false,isSell);            
        }  

        amount = amount - taxAmount;

        super._update(from, to, amount);          
    }  

    function takeFee(address from,uint256 amount) internal returns(uint256) {//总共10%
        super._update(from, address(this), amount * 50 / 1000); //5%
        super._update(from, _destroyAddress, amount * 20 / 1000); //2%
        super._update(from, address(this), amount * 15 / 1000); //1.5%
        super._update(from, feeAddress, amount * 15 / 1000); //1.5%
        feeAmount1 = feeAmount1 + amount * 50 / 1000;
        feeAmount2 = feeAmount2 + amount * 15 / 1000;        
        return amount * 10 / 100;
    }

    function recycle(uint256 amount) external {
        require(STAKING == msg.sender, "cycle");
        uint256 maxBurn = super.balanceOf(_uniswapV2Pair) / 3;
        uint256 burn_amount = amount >= maxBurn ? maxBurn : amount;
        super._transfer(_uniswapV2Pair, STAKING, burn_amount);
        IUniswapV2Pair(_uniswapV2Pair).sync();
    }

    function swapTokenForUsdt(
        uint256 tokenAmount,
        address recv
    ) private lockTheSwap returns(uint256) {
        uint256 before = IERC20(USDT).balanceOf(tokenRec);
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = USDT;
        
        uniswapV2Router.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            tokenAmount,
            0,
            path,
            tokenRec,
            block.timestamp
        );
        uint256 _usdtOut = IERC20(USDT).balanceOf(tokenRec) - before;
        IERC20(USDT).transferFrom(tokenRec, recv, _usdtOut);
        return _usdtOut;
    }

    function withDrawalToken(address token, address _address, uint amount) external onlyOwner {

        IERC20(token).transfer(_address, amount);

    }   

    function _getReserves(address pair) public view returns (uint256 rOther, uint256 rThis, uint256 balanceOther){
        IUniswapV2Pair mainPair = IUniswapV2Pair(pair);
        (uint r0, uint256 r1,) = mainPair.getReserves();

        address tokenOther = mainPair.token0();
        if (tokenOther < address(this)) {
            rOther = r0;
            rThis = r1;
        } else {
            rOther = r1;
            rThis = r0;
        }

        balanceOther = IERC20(tokenOther).balanceOf(pair);
    }

    function _isRemoveLiquidity(address pair,uint256 amount) internal view returns (uint256 liquidity){
        (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves(pair);
        if (balanceOther < rOther) {
            liquidity = (amount * IUniswapV2Pair(pair).totalSupply()) /
            (balanceOf(pair)- amount);
        } else {
            uint256 amountOther;
            if (rOther > 0 && rThis > 0) {
                amountOther = rThis * rOther / (rThis-amount)- rOther;
                require(balanceOther >= amountOther + rOther);
            }
        }
    }

    function calLiquidity(
        address pair,
        uint256 balanceA,
        uint256 amount,
        uint256 r0,
        uint256 r1
    ) private view returns (uint256 liquidity, uint256 feeToLiquidity) {
        uint256 pairTotalSupply = IUniswapV2Pair(pair).totalSupply();
        address feeTo = IUniswapV2Factory(uniswapV2Router.factory()).feeTo();
        bool feeOn = feeTo != address(0);
        uint256 _kLast = IUniswapV2Pair(pair).kLast();
        if (feeOn) {
            if (_kLast != 0) {
                uint256 rootK = Math.sqrt(r0 * r1);
                uint256 rootKLast = Math.sqrt(_kLast);
                if (rootK > rootKLast) {
                    uint256 numerator = pairTotalSupply * (rootK - rootKLast) * 8;
                    uint256 denominator = rootK * 17 + rootKLast*8;
                    feeToLiquidity = numerator / denominator;
                    if (feeToLiquidity > 0) pairTotalSupply += feeToLiquidity;
                }
            }
        }
        uint256 amount0 = balanceA - r0;
        if (pairTotalSupply == 0) {
            if (amount0 > 0) {
                liquidity = Math.sqrt(amount0 * amount) - 1000;
            }
        } else {
            liquidity = Math.min(
                (amount0 * pairTotalSupply) / r0,
                (amount * pairTotalSupply) / r1
            );
        }
    }

    function _isAddLiquidity(address pair,uint256 amount) internal view returns (uint256 liquidity){
        (uint256 rOther, uint256 rThis, uint256 balanceOther) = _getReserves(pair);
        uint256 amountOther;
        if (rOther > 0 && rThis > 0) {
            amountOther = amount * rOther / rThis;
        }
        //isAddLP
        if (balanceOther >= rOther + amountOther) {
            (liquidity,) = calLiquidity(pair, balanceOther, amount, rOther, rThis);
        }
    }

    function isContract(address _address) public view returns (bool) {
        uint32 size;
        assembly {
            size := extcodesize(_address)
        }
        return (size > 24);
    }

    function V2Pair() external view returns (address){
        return _uniswapV2Pair;
    }

    function getReserveU() external view returns (uint112){
        uint256 bal = IERC20(USDT).balanceOf(_uniswapV2Pair);
        return uint112(bal);
    }

    /// Preventing flash loan config
    mapping(address => uint32) public lastTradeBlock;
    mapping(address => uint32) public lastBuyBlock;
    uint32  public minBlocksBeforeSell = 2;   // 买入后至少 2 块后才能卖
    bool    public oneTradePerBlock = true;   // 每地址每块仅一次交易（买/卖/转）
    bool private bAntiFlashloanGuard = true;

    function setTwapConfig(uint32 _minBlocksBeforeSell, bool _bAntiFlashloanGuard, bool _oneTradePerBlock) external onlyOwner {
        minBlocksBeforeSell = _minBlocksBeforeSell;
        bAntiFlashloanGuard = _bAntiFlashloanGuard;
        oneTradePerBlock = _oneTradePerBlock;
    }

    /// 同块限频 + 买后 N 块内禁止卖（防同交易闪电贷）
    function _antiFlashloanGuard(address from, address to, bool isBuy, bool isSell) internal {
        if (inSwap) return;
        if (!bAntiFlashloanGuard) return;

        address trader = isBuy ? to : from;  // 只对买方或卖方地址限频
        // 1) 同块限频（对 tx.origin 或对 from/to 做限制）
        if (oneTradePerBlock && !isExcludedFromFees[trader]) {
            require(lastTradeBlock[tx.origin] != block.number, "one trade per block");
            lastTradeBlock[tx.origin] = uint32(block.number);
        }

        // 2) 买后 N 块内禁止卖
        if (isSell && !isExcludedFromFees[from]) {
            require(block.number > lastBuyBlock[from] + minBlocksBeforeSell, "sell too soon after buy");
        }
        if (isBuy && !isExcludedFromFees[to]) {
            lastBuyBlock[to] = uint32(block.number);
        }
    }        

    bool private inSwap;
    modifier lockTheSwap() {
        inSwap = true;
        _;
        inSwap = false;
    }    
}