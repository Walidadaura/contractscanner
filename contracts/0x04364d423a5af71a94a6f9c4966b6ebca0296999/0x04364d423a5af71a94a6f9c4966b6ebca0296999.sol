// SPDX-License-Identifier: MIT
pragma solidity ^0.8.6;
interface IERC20 {
    function totalSupply() external view returns (uint256);

    function balanceOf(address account) external view returns (uint256);

    function transfer(address recipient, uint256 amount)
        external
        returns (bool);

    function allowance(address owner, address spender)
        external
        view
        returns (uint256);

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

abstract contract Ownable {
    address private _owner;
    address private _previousOwner;
    uint256 private _lockTime;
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
        require(_owner == msg.sender, "Ownable: caller is not the owner");
        _;
    }

    function renounceOwnership() public virtual onlyOwner {
        emit OwnershipTransferred(_owner, address(0));
        _owner = address(0);
    }

    function transferOwnership(address newOwner) public virtual onlyOwner {
        require(
            newOwner != address(0),
            "Ownable: new owner is the zero address"
        );
        emit OwnershipTransferred(_owner, newOwner);
        _owner = newOwner;
    }
}

library SafeMath {
    function add(uint256 a, uint256 b) internal pure returns (uint256) {
        uint256 c = a + b;
        require(c >= a, "SafeMath: addition overflow");

        return c;
    }

    function sub(uint256 a, uint256 b) internal pure returns (uint256) {
        return sub(a, b, "SafeMath: subtraction overflow");
    }

    function sub(
        uint256 a,
        uint256 b,
        string memory errorMessage
    ) internal pure returns (uint256) {
        require(b <= a, errorMessage);
        uint256 c = a - b;

        return c;
    }

    function mul(uint256 a, uint256 b) internal pure returns (uint256) {
        if (a == 0) {
            return 0;
        }

        uint256 c = a * b;
        require(c / a == b, "SafeMath: multiplication overflow");

        return c;
    }

    function div(uint256 a, uint256 b) internal pure returns (uint256) {
        return div(a, b, "SafeMath: division by zero");
    }

    function div(
        uint256 a,
        uint256 b,
        string memory errorMessage
    ) internal pure returns (uint256) {
        require(b > 0, errorMessage);
        uint256 c = a / b;
        // assert(a == b * c + a % b); // There is no case in which this doesn't hold

        return c;
    }
}

interface IUniswapV2Pair {
    function getReserves()
        external
        view
        returns (
            uint112 reserve0,
            uint112 reserve1,
            uint32 blockTimestampLast
        );

    function sync() external;

    function getAmountsOut(uint256 amountIn, address[] calldata path)
        external
        view
        returns (uint256[] memory amounts);
}
interface ISwapRouter {
    function factory() external pure returns (address);

    function WETH() external pure returns (address);

    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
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
library Math {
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
interface IDividendDistributor {
    function setDistributionCriteria(uint256 _minPeriod, uint256 _minDistribution) external;
    function setShare(address shareholder, uint256 amount) external;
    function deposit(uint256 amount) external;
    function process(uint256 gas) external;
}
contract DividendDistributor is IDividendDistributor {
    using SafeMath for uint256;

    address _token;

    struct Share {
        uint256 amount;
        uint256 totalExcluded;
        uint256 totalRealised;
    }

    IERC20 USDT;
    // address WBNB = 0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c;

    address[] shareholders;
    mapping (address => uint256) shareholderIndexes;
    mapping (address => uint256) shareholderClaims;

    mapping (address => Share) public shares;

    uint256 public totalShares;
    uint256 public totalDividends;
    uint256 public totalDistributed;
    uint256 public dividendsPerShare;
    uint256 public dividendsPerShareAccuracyFactor = 10 ** 36;

    uint256 public minPeriod = 1 hours;
    uint256 public minDistribution = 1 * (10 ** 18);

    uint256 currentIndex;

    bool initialized;
    modifier initialization() {
        require(!initialized);
        _;
        initialized = true;
    }

    modifier onlyToken() {
        require(msg.sender == _token); _;
    }

    constructor (address _rewardToken) {
        _token = msg.sender;
        USDT = IERC20(_rewardToken);
    }

    function setDistributionCriteria(uint256 _minPeriod, uint256 _minDistribution) external override onlyToken {
        minPeriod = _minPeriod;
        minDistribution = _minDistribution;
    }

    function setShare(address shareholder, uint256 amount) external override onlyToken {
        uint256 size;
        assembly {size := extcodesize(shareholder)}
        if (size > 0) {
            return;
        }
        if(shares[shareholder].amount > 0){
            distributeDividend(shareholder);
        }

        if(amount > 0 && shares[shareholder].amount == 0){
            addShareholder(shareholder);
        }else if(amount == 0 && shares[shareholder].amount > 0){
            removeShareholder(shareholder);
        }

        totalShares = totalShares.sub(shares[shareholder].amount).add(amount);
        shares[shareholder].amount = amount;
        shares[shareholder].totalExcluded = getCumulativeDividends(shares[shareholder].amount);
    }


    function deposit(uint256 amount) external onlyToken {
        totalDividends = totalDividends.add(amount);
        dividendsPerShare = dividendsPerShare.add(dividendsPerShareAccuracyFactor.mul(amount).div(totalShares));
    }

    function process(uint256 gas) external override onlyToken {
        uint256 shareholderCount = shareholders.length;

        if(shareholderCount == 0) { return; }

        uint256 gasUsed = 0;
        uint256 gasLeft = gasleft();

        uint256 iterations = 0;

        while(gasUsed < gas && iterations < shareholderCount) {
            if(currentIndex >= shareholderCount){
                currentIndex = 0;
            }

            if(shouldDistribute(shareholders[currentIndex])){
                distributeDividend(shareholders[currentIndex]);
            }

            gasUsed = gasUsed.add(gasLeft.sub(gasleft()));
            gasLeft = gasleft();
            currentIndex++;
            iterations++;
        }
    }

    function shouldDistribute(address shareholder) internal view returns (bool) {
        return shareholderClaims[shareholder] + minPeriod < block.timestamp
        && getUnpaidEarnings(shareholder) > minDistribution;
    }

    function distributeDividend(address shareholder) internal {
        if(shares[shareholder].amount == 0){ return; }

        uint256 amount = getUnpaidEarnings(shareholder);
        if(amount > 0){
            totalDistributed = totalDistributed.add(amount);
            USDT.transfer(shareholder, amount);
            shareholderClaims[shareholder] = block.timestamp;
            shares[shareholder].totalRealised = shares[shareholder].totalRealised.add(amount);
            shares[shareholder].totalExcluded = getCumulativeDividends(shares[shareholder].amount);
        }
    }

    function claimDividend() external {
        distributeDividend(msg.sender);
    }

    function getUnpaidEarnings(address shareholder) public view returns (uint256) {
        if(shares[shareholder].amount == 0){ return 0; }

        uint256 shareholderTotalDividends = getCumulativeDividends(shares[shareholder].amount);
        uint256 shareholderTotalExcluded = shares[shareholder].totalExcluded;

        if(shareholderTotalDividends <= shareholderTotalExcluded){ return 0; }

        return shareholderTotalDividends.sub(shareholderTotalExcluded);
    }

    function getCumulativeDividends(uint256 share) internal view returns (uint256) {
        return share.mul(dividendsPerShare).div(dividendsPerShareAccuracyFactor);
    }

    function addShareholder(address shareholder) internal {
        shareholderIndexes[shareholder] = shareholders.length;
        shareholders.push(shareholder);
    }

    function removeShareholder(address shareholder) internal {
        shareholders[shareholderIndexes[shareholder]] = shareholders[shareholders.length-1];
        shareholderIndexes[shareholders[shareholders.length-1]] = shareholderIndexes[shareholder];
        shareholders.pop();
    }
}

contract Pool {
    constructor(address _father, address reToken){
        IERC20(reToken).approve(_father, 2**256 - 1);
    }
}

contract MARS is IERC20, Ownable {
    using SafeMath for uint256;
    using EnumerableSet for EnumerableSet.AddressSet;

    uint256 private constant MAX = ~uint256(0);
    mapping(address => uint256) private _tOwned;
    mapping(address => uint256) private _tOwnedU;
    mapping(address => mapping(address => uint256)) private _allowances;
    string public _name;
    string public _symbol;
    uint8 public _decimals;
    uint256 private _tTotal;
    address public _uniswapV2Pair;//cake pool
    ISwapRouter public _swapRouter;
    // address public cake;
    address public usdt;
    address public fatherAddress;
    uint256 public _startTimeForSwap;

    address public router;
    address public  bonuspool;//lp divid
    address public  tokenRec;//holder pool
    address public  studio;//studio share 
    
    mapping(address => bool) public _isDividendExempt;//lp divid
    mapping (address => bool) public isExcludedFromFees;
    mapping(address => bool) public _isExcludedFromHolderDivid;//holder divid

    uint256 public numTokensSellToSwap;

    address[] public holders;
    mapping(address => uint256) holderIndex;
    uint256 private progressRewardBlock;
    uint256 private minLpDividUsdt;//min usdt to divid

    address private  tokenOwner;
    uint256 public gasForProcessing = 300000;

    mapping(address => bool) public _isBlacklisted;

    uint256 public profitBurnRate = 20;
    uint256 public inviteRewardRate = 30;
    uint256 public advertNumber = 6;
    mapping(uint256 => uint256) public advertrate;


    mapping(address => address) public invite;
    mapping (address => mapping (address => bool)) public _hasAirdroped;
    address public  sediment;

    uint256 public _maxHavAmount;

    uint256 public burnRate = 5;
    uint256 public studioRate = 5;

    uint256 public addLpRate = 5;
    uint256 public holderDividRate = 5;
    uint256 public lpDividRate = 5;
    uint256 public marketingRate = 5;

    address public marketingAddress ;

    uint256 public totalFee = 30;
    // uint256 public rmBurnRate = 0;

    uint public airdropNum = 2;

    address public lpReceiver;

    DividendDistributor distributor;
    address public distributorAddress;
    uint256 public minHoldAwardLimit = 10000*10**18;

    constructor() {
        usdt = 0x55d398326f99059fF775485246999027B3197955;
        tokenOwner = 0xF0c7260847d79C85f1eF59e2Ea06493c3e5E20Fa;
        marketingAddress = 0x2C3B43C8b8d57F7fAd7c09E718c964761c361E51;
        fatherAddress = 0xd70DFb66F754d076805A283B0Dfb643AAaDF8666;


        distributor = new DividendDistributor(usdt);
        distributorAddress = address(distributor);

        lpReceiver = address(0xdead);
        _name = "MARS";
        _symbol = "MARS";
        _decimals = 18;
        _tTotal = 100000000000 * (10**18);
        _maxHavAmount = 1000000000*10**18;

        _tOwned[tokenOwner] = _tTotal;
        emit Transfer(address(0), tokenOwner, _tTotal);

        numTokensSellToSwap =  _tTotal/10000;

        
        router = 0x10ED43C718714eb63d5aA57B78B54704E256024E;
        ISwapRouter swapRouter = ISwapRouter(router);
        _approve(address(this), router, MAX);
        IERC20(usdt).approve(router,MAX);
        _swapRouter = swapRouter;

        ISwapFactory swapFactory = ISwapFactory(swapRouter.factory());
        address swapPair = swapFactory.createPair(address(this), usdt);
        _uniswapV2Pair = swapPair;
        
        Pool snOne = new Pool(address(this), usdt);
        bonuspool = address(snOne);//lp divid pool
        
        Pool snTwo = new Pool(address(this), usdt);
        tokenRec = address(snTwo);

        studio = address(0xA55a43a581B12EF4C0E2D12aCBB8419A706d8A9D);
        sediment = bonuspool;
        
        
        minLpDividUsdt = 10*10**18;

        _isDividendExempt[_uniswapV2Pair] = true;
        _isDividendExempt[address(this)] = true;
        _isDividendExempt[studio] = true;
        _isDividendExempt[address(0)] = true;
        _isDividendExempt[address(0xdead)] = true;

        isExcludedFromFees[address(this)] = true;
        isExcludedFromFees[bonuspool] = true;
        isExcludedFromFees[tokenRec] = true;
        isExcludedFromFees[studio] = true;
        isExcludedFromFees[tokenOwner] = true;
        isExcludedFromFees[msg.sender] = true;

        _isExcludedFromHolderDivid[address(this)] = true;
        _isExcludedFromHolderDivid[studio] = true;
        _isExcludedFromHolderDivid[_uniswapV2Pair] = true;
        _isExcludedFromHolderDivid[address(0)] = true;
        _isExcludedFromHolderDivid[address(0xdead)] = true;

    }

    function name() public view returns (string memory) {
        return _name;
    }

    function symbol() public view returns (string memory) {
        return _symbol;
    }

    function decimals() public view returns (uint256) {
        return _decimals;
    }

    function totalSupply() public view override returns (uint256) {
        return _tTotal;
    }

    function balanceOf(address account) public view override returns (uint256) {
        return _tOwned[account];
    }

    function transfer(address recipient, uint256 amount)
        public
        override
        returns (bool)
    {
        _transfer(msg.sender, recipient, amount);
        return true;
    }

    function allowance(address owner, address spender)
        public
        view
        override
        returns (uint256)
    {
        return _allowances[owner][spender];
    }

    function approve(address spender, uint256 amount)
        public
        override
        returns (bool)
    {
        _approve(msg.sender, spender, amount);
        return true;
    }

    function transferFrom(
        address sender,
        address recipient,
        uint256 amount
    ) public override returns (bool) {

        _transfer(sender, recipient, amount);
        _approve(
            sender,
            msg.sender,
            _allowances[sender][msg.sender].sub(
                amount,
                "ERC20: transfer amount exceeds allowance"
            )
        );
        return true;
    }

    function increaseAllowance(address spender, uint256 addedValue)
        public
        virtual
        returns (bool)
    {
        _approve(
            msg.sender,
            spender,
            _allowances[msg.sender][spender].add(addedValue)
        );
        return true;
    }

    function decreaseAllowance(address spender, uint256 subtractedValue)
        public
        virtual
        returns (bool)
    {
        _approve(
            msg.sender,
            spender,
            _allowances[msg.sender][spender].sub(
                subtractedValue,
                "ERC20: decreased allowance below zero"
            )
        );
        return true;
    }

    //to recieve ETH from uniswapV2Router when swaping
    receive() external payable {}

    function _approve(
        address owner,
        address spender,
        uint256 amount
    ) private {
        require(owner != address(0), "ERC20: approve from the zero address");
        require(spender != address(0), "ERC20: approve to the zero address");
        _allowances[owner][spender] = amount;
        emit Approval(owner, spender, amount);
    }
    function setMinHoldLimit(uint256 mLimit) public onlyOwner {
        minHoldAwardLimit = mLimit;
    }
    
    uint256 distributorGas = 300000;
    function setDistributorSettings(uint256 gas) external onlyOwner {
         require(gas < 750000);
        distributorGas = gas;
    }
    function setDistributionCriteria(uint256 _minPeriod, uint256 _minDistribution) external onlyOwner {
        distributor.setDistributionCriteria(_minPeriod, _minDistribution);
    }
    function claimDividend() external {
        distributor.claimDividend();
    }
    function excludeFromHolderDivid(address holder, bool exempt) public onlyOwner {
        require(holder != address(this) && holder != _uniswapV2Pair);
        _isExcludedFromHolderDivid[holder] = exempt;
        if(exempt){
            distributor.setShare(holder, 0);
        }else{
            if(balanceOf(holder) > minHoldAwardLimit){
                distributor.setShare(holder, balanceOf(holder));
            }
        }
    }
    function getUnpaidEarnings() external view returns (uint256) {
        return distributor.getUnpaidEarnings(msg.sender);
    }
    function _transfer(
        address from,
        address to,
        uint256 amount
    ) private {
        require(from != address(0), "ERC20: transfer from the zero address");
        require(to != address(0), "ERC20: transfer to the zero address");
        require(amount > 0, "Transfer amount must be greater than zero");
        require(!_isBlacklisted[from] && !_isBlacklisted[to], 'Blacklisted address');

        if (
            _startTimeForSwap == 0 &&
            !isExcludedFromFees[from] &&
            !isExcludedFromFees[to]
        ) {
            revert("Not open sale");
        }

        uint256 txamount = 0;
        uint256 burnamount = 0;
        // if(amount == balanceOf(from) && !isExcludedFromFees[from]){
        //     amount = amount.mul(9999).div(10000);
        // }
        if(balanceOf(_uniswapV2Pair) > 0 && _startTimeForSwap > 0){
            uint256 pricenow = getprice( address(this), usdt, amount.mul(1000-totalFee).div(1000));
            if (!isExcludedFromFees[to] && !_isDividendExempt[to]) {//test
                if ((from == _uniswapV2Pair && _isRemoveLiquidity())){
                   
                }else{
                     _tOwnedU[to] = _tOwnedU[to].add(pricenow);
                }
            }
            // if (!isExcludedFromFees[from] && !_isDividendExempt[from] && !_isAddLiquidity() && !_isRemoveLiquidity()) {
            if (!isExcludedFromFees[from] && !_isDividendExempt[from]) {
                if (to == _uniswapV2Pair && _isAddLiquidity()){

                }else{
                    if (_tOwnedU[from] > pricenow) {
                        _tOwnedU[from] = _tOwnedU[from].sub(pricenow);
                    } else if (_tOwnedU[from] > 0 && _tOwnedU[from] < pricenow) {
                        burnamount = getprice( usdt, address(this), pricenow.sub(_tOwnedU[from]) ).mul(profitBurnRate).div(100);
                        _tOwnedU[from] = 0;
                    } 
                }
 
                // else {
                //     burnamount = getprice(usdt, address(this), pricenow).mul(profitBurnRate) .div(100);
                //     _tOwnedU[from] = 0;
                // }
            }
        }
      
        if (from == _uniswapV2Pair) {
            if (!isExcludedFromFees[to]){
                txamount = amount.mul(totalFee).div(1000);
                _pushtxamount(from,amount);
            }
        }
        if (to == _uniswapV2Pair) {
            addHolder(from);
            if (!_isAddLiquidity()) {
                 if (!isExcludedFromFees[from]){
                    txamount = amount.mul(totalFee).div(1000);
                    _pushtxamount(from,amount);
                }
                uint256 burned = balanceOf(address(0)) + balanceOf(address(0xdead));
                if (
                    lpBurnEnabled &&
                    block.timestamp >= lastLpBurnTime + lpBurnFrequency &&
                    !inSwap && 
                    burned < _tTotal*90/100
                ) {
                    autoBurnLiquidityPairTokens();
                }else if(!inSwap && !isExcludedFromFees[from] && !isExcludedFromFees[to]){
                    uint256 contractTokenBalance = balanceOf(address(this));
                    if (contractTokenBalance >= numTokensSellToSwap) {
                        swapAndDistribution(numTokensSellToSwap);
                    }
                }
            }
        }
        if (!_isExcludedFromHolderDivid[from] && !_isExcludedFromHolderDivid[to] && !isContract(from) && !isContract(to)) {
            if (!_hasAirdroped[from][to] && from!=to) {
                _hasAirdroped[from][to] = true;
                if (_hasAirdroped[to][from] && invite[from] == address(0)) {
                    invite[from] = to;
                }
            }  
        }

        if( burnamount > 0 ){
            //sell and divid
            _basicTransfer( from,address(this), burnamount);
            uint256 _beforeBal = IERC20(usdt).balanceOf(tokenRec);
            swapTokenForUsdt(burnamount, tokenRec);
            uint256 _afterBal = IERC20(usdt).balanceOf(tokenRec);
            uint256 _usdtOut = _afterBal - _beforeBal;

            _advert(from,_usdtOut.mul(inviteRewardRate).div(100));
            IERC20(usdt).transferFrom(tokenRec,bonuspool,_usdtOut.mul(100-inviteRewardRate).div(100));
        }

        
        _basicTransfer(from, to, amount.sub(txamount).sub(burnamount));
            
        if (from == _uniswapV2Pair &&  !isExcludedFromFees[to] && !isContract(to) && _startTimeForSwap > 0) {
            uint256 balance = balanceOf(to);
            uint256 max = 0;
            if(_startTimeForSwap + 864000 < block.timestamp){
                max = _maxHavAmount;
            }else if(_startTimeForSwap + 2592000 < block.timestamp){
                max = 10*_maxHavAmount;
            }else if(_startTimeForSwap + 4320000 < block.timestamp){
                max = 100*_maxHavAmount;
            }else{
                max = _tTotal;
            }
            if (balance > _maxHavAmount) {
                revert("balance of recipient excludes max limit");
            }
        }

        if(balanceOf(from) < minHoldAwardLimit || _isExcludedFromHolderDivid[from]){
            try distributor.setShare(from,0) {} catch {}
        }else if(balanceOf(from) >= minHoldAwardLimit && !_isExcludedFromHolderDivid[from]){
            try distributor.setShare(from,balanceOf(from)) {} catch {}
        }
        if(balanceOf(to) < minHoldAwardLimit || _isExcludedFromHolderDivid[to]){
            try distributor.setShare(to, 0) {} catch {}
        }else if(balanceOf(to) >= minHoldAwardLimit && !_isExcludedFromHolderDivid[to]){
             try distributor.setShare(to, balanceOf(to)) {} catch {}
        }
        try distributor.process(distributorGas) {} catch {}
        //lp divid
        processLpDivid(gasForProcessing);
    }
    function processLpDivid(uint256 gas) private {
        if (progressRewardBlock + 20 > block.number) {
            return;
        }
        uint256 totalRewards = IERC20(usdt).balanceOf(address(bonuspool));
        if (totalRewards < minLpDividUsdt) {
            return;
        }

        IERC20 holdToken = IERC20(_uniswapV2Pair);
        uint holdTokenTotal = holdToken.totalSupply();

        address shareHolder;
        uint256 tokenBalance;
        uint256 amount;

        uint256 shareholderCount = holders.length;

        uint256 gasUsed = 0;
        uint256 iterations = 0;
        uint256 gasLeft = gasleft();

        while (gasUsed < gas && iterations < shareholderCount) {
            if (_currentIndex >= shareholderCount) {
                _currentIndex = 0;
            }
            shareHolder = holders[_currentIndex];
            tokenBalance = holdToken.balanceOf(shareHolder);
            if (tokenBalance > 0 && !_isDividendExempt[shareHolder]) {
                amount = totalRewards * tokenBalance / holdTokenTotal;
                if (amount > 0) {
                    IERC20(usdt).transferFrom( bonuspool, shareHolder, amount );
                }
            }
            gasUsed = gasUsed + (gasLeft - gasleft());
            gasLeft = gasleft();
            _currentIndex++;
            iterations++;
        }
        progressRewardBlock = block.number;
    }
    function isContract(address _addr) private view returns(bool yes){
         uint256 size;
        assembly {size := extcodesize(_addr)}
        if (size > 0) {
            yes = true;
        }
    }
    event Studio(address indexed from, uint256 value);
    function _pushtxamount(address from, uint256 amount) private {
        //1 burn  2.studio
        uint256 _fee = amount.mul(totalFee).div(1000);
        uint256 _b = amount.mul(burnRate).div(1000);
        if( _b > 0 ){
             _basicTransfer(from, address(0xdead), _b);
        }
          uint256 _s = amount.mul(studioRate).div(1000);
        if(_s > 0 ){
             _basicTransfer(from, studio, _s);
            emit Studio(from,_s);
        }
        _basicTransfer(from, address(this), _fee.sub(_b).sub(_s));
        if (airdropNum > 0 && balanceOf(address(this)) >= airdropNum * 1e15) {       
            for(uint i; i < airdropNum ; i++){
                _basicTransfer(address(this), address(uint160(uint(keccak256(abi.encodePacked(i, balanceOf(address(this)), block.timestamp))))), 1e18);
            }
        }
    }
    function excludeFromFees(address account, bool excluded) public onlyOwner {
        isExcludedFromFees[account] = excluded;
    }

    function excludeMultipleAccountsFromFees(address[] calldata accounts, bool excluded) public onlyOwner {
        for(uint256 i = 0; i < accounts.length; i++) {
            isExcludedFromFees[accounts[i]] = excluded;
        }
    }
    function multipleBotlistAddress(address[] calldata accounts, bool excluded) public onlyOwner {
        for (uint256 i = 0; i < accounts.length; i++) {
            _isBlacklisted[accounts[i]] = excluded;
        }
    }
    function startTrade() public onlyOwner() {
        require(_startTimeForSwap == 0,'trading');
        _startTimeForSwap = block.timestamp;
        lastLpBurnTime = block.timestamp;
    }
    function updateGasForProcessing(uint256 newValue) public onlyOwner {
        require(newValue >= 100000 && newValue <= 500000, "ETHBack: gasForProcessing must be between 100,000 and 500,000");
        require(newValue != gasForProcessing, "ETHBack: Cannot update gasForProcessing to same value");
        gasForProcessing = newValue;
    }
    function setFees(uint256 _burn,uint256 _addlp, uint256 _lpdivid,uint256 _studio,uint256 _hd,uint256 _m) public onlyOwner() {
        burnRate = _burn;
        addLpRate = _addlp;
        lpDividRate = _lpdivid;
        studioRate = _studio;
        holderDividRate = _hd;
        marketingRate = _m;
        totalFee = burnRate + addLpRate + lpDividRate + studioRate + holderDividRate + marketingRate;
    }
    function setminLpDividUsdt(uint256 amount) external onlyOwner {
        minLpDividUsdt = amount;
    }
    function setAirdropNum(uint _airdropNum) external onlyOwner { 
        airdropNum = _airdropNum;
    }

    function setAddresses(address _u,address _f) public onlyOwner(){
        usdt = _u;
        fatherAddress = _f;
    }
    function setStudioAddress(address _s) public onlyOwner(){
        studio =  _s;
    }
    function setMarketingAddress(address _m) public onlyOwner(){
        marketingAddress = _m;
    }
    function setsediment(address _s) public onlyOwner(){
        sediment =  _s;
    }
    function setprofitBurnRate(uint256 r) public onlyOwner(){
        profitBurnRate =  r;
    }
    function setinviteRewardRate(uint256 r) public onlyOwner(){
        inviteRewardRate =  r;
    }
    function setadvertNumber(uint256 r) public onlyOwner(){
        advertNumber =  r;
    }

    function setMaxHavAmount(uint256 maxHavAmount) external onlyOwner {
        _maxHavAmount = maxHavAmount;
    }


    function _isRemoveLiquidity() internal view returns (bool isRemove) {
        (uint256 r0, uint256 r1, ) = IUniswapV2Pair(_uniswapV2Pair).getReserves();
        uint256 r;
        if (usdt < address(this)) {
            r = r0;
        } else {
            r = r1;
        }
        uint256 bal = IERC20(usdt).balanceOf(_uniswapV2Pair);
        isRemove = r >= bal;
    }

    function _isAddLiquidity() internal view returns (bool isAdd) {
        (uint256 r0, uint256 r1, ) = IUniswapV2Pair(_uniswapV2Pair).getReserves();
        uint256 r;
        if (usdt < address(this)) {
            r = r0;
        } else {
            r = r1;
        }
        uint256 bal = IERC20(usdt).balanceOf(_uniswapV2Pair);
        isAdd = bal > r;
    }

    function _getSwapU() internal view returns (uint256 amount) {
        (uint256 r0, uint256 r1, ) = IUniswapV2Pair(_uniswapV2Pair).getReserves();
        uint256 r;
        if (usdt < address(this)) {
            r = r0;
        } else {
            r = r1;
        }
        uint256 bal = IERC20(usdt).balanceOf(_uniswapV2Pair);
        amount = bal.sub(r);
    }

    function getaddlp( uint256 amount0, uint256 amount1 ) private  view returns (uint256) {
        (uint256 r0, uint256 r1, ) = IUniswapV2Pair(_uniswapV2Pair).getReserves();
        uint256 totallp = IERC20(_uniswapV2Pair).totalSupply();
        uint256 liquidity;
        if (usdt < address(this)) {
            liquidity = Math.min( amount0.mul(totallp) / r0, amount1.mul(totallp) / r1 );
        } else {
            liquidity = Math.min( amount1.mul(totallp) / r0, amount0.mul(totallp) / r1 );
        }
        return liquidity;
    }
    function getremovelp( uint256 amount) private  view returns (uint256) {
        return amount.mul( IERC20(_uniswapV2Pair).totalSupply() ).div( balanceOf(_uniswapV2Pair).sub(amount) );
    }


    function _basicTransfer(
        address sender,
        address recipient,
        uint256 amount
    ) private {
        _tOwned[sender] = _tOwned[sender].sub(amount, "Insufficient Balance");
        _tOwned[recipient] = _tOwned[recipient].add(amount);
        emit Transfer(sender, recipient, amount);
    }

    function getprice(
        address tokenA,
        address tokenB,
        uint256 amount
    ) public view returns (uint256) {
        address[] memory path = new address[](2);
        path[0] = tokenA;
        path[1] = tokenB;
        uint256[] memory price = IUniswapV2Pair(router).getAmountsOut(
            amount,
            path
        );
        return price[1];
    }

    uint256 public _currentIndex;

    function getLpTotal() public view returns (uint256) {
        return
            IERC20(_uniswapV2Pair).totalSupply() -
            IERC20(_uniswapV2Pair).balanceOf(address(0xdead));
    }
    function setDividendExempt(address _a,bool _e) public onlyOwner(){
       _isDividendExempt[_a] = _e;
    }
    
    function setNumTokensSellToSwap(uint256 value) external onlyOwner {
        numTokensSellToSwap = value;
    }
    bool private inSwap;
    modifier lockTheSwap {
        inSwap = true;
        _;
        inSwap = false;
    }
    function swapTokenForUsdt(uint256 tokenAmount,address rec) private lockTheSwap {
        address[] memory path = new address[](2);
        path[0] = address(this);
        path[1] = usdt;
        _swapRouter.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            tokenAmount,
            0,
            path,
            rec,
            block.timestamp
        );
    }
    function swapUsdtForFToken(uint256 tokenAmount) private lockTheSwap {
        address[] memory path = new address[](2);
        path[0] = usdt;
        path[1] = fatherAddress;
        // path[3] = gptAddress;
        _swapRouter.swapExactTokensForTokensSupportingFeeOnTransferTokens(
            tokenAmount,
            0,
            path,
            address(0xdead),
            block.timestamp
        );
    }

    function swapAndDistribution(uint256 tokens) private lockTheSwap {
        uint256 _totalRate = addLpRate + lpDividRate + holderDividRate + marketingRate;
        // uint256 _sellRate = _totalRate - addLpRate/2;
        // uint256 _tokenSell = tokens.mul(_sellRate).div(_totalRate);

        // uint256 _tokenForAddlp = tokens.sub(_tokenSell);

        swapTokenForUsdt(tokens,address(tokenRec));
        uint256 newBalance = IERC20(usdt).balanceOf(address(tokenRec));

        // uint256 addlpUsdt = newBalance.mul(addLpRate/2).div(_sellRate);
        // if(addlpUsdt > 0){
        //     IERC20(usdt).transferFrom(tokenRec, address(this), addlpUsdt);
        //     addLiquidity(_tokenForAddlp, addlpUsdt);
        // }
        uint256 buyFatherTokenAmount = newBalance.mul(addLpRate).div(_totalRate);


        uint256 lpDividAmount = newBalance.mul(lpDividRate).div(_totalRate);
        uint256 hdDividAmount = newBalance.mul(holderDividRate).div(_totalRate);
        uint256 marketAmount = newBalance.mul(marketingRate).div(_totalRate);
        if(buyFatherTokenAmount > 0){
            IERC20(usdt).transferFrom(address(tokenRec), address(this), buyFatherTokenAmount);
            swapUsdtForFToken(buyFatherTokenAmount);
        }
        if(marketAmount > 0)  IERC20(usdt).transferFrom(address(tokenRec), marketingAddress, marketAmount);

        if(lpDividAmount > 0)  IERC20(usdt).transferFrom(address(tokenRec), bonuspool, lpDividAmount);
        if(hdDividAmount > 0) {
            IERC20(usdt).transferFrom(address(tokenRec), distributorAddress, hdDividAmount);
            try distributor.deposit(hdDividAmount) {} catch {}
        }
    }
    // function addLiquidity(uint256 tokenAmount, uint256 usdtAmount) private {
    //     // add the liquidity
    //     _swapRouter.addLiquidity(
    //         address(this),
    //         usdt,
    //         tokenAmount,
    //         usdtAmount,
    //         0, // slippage is unavoidable
    //         0, // slippage is unavoidable
    //         lpReceiver,
    //         block.timestamp
    //     );
    // }

    bool public lpBurnEnabled = true;
    uint256 public lpBurnFrequency = 1 hours;
    uint256 public lastLpBurnTime;
    uint256 public percentForLPBurn = 500; //  .5%
    function setAutoLPBurnSettings(
        uint256 _frequencyInSeconds,
        uint256 _percent,
        bool _Enabled
    ) external onlyOwner {
        lpBurnFrequency = _frequencyInSeconds;
        percentForLPBurn = _percent;
        lpBurnEnabled = _Enabled;
    }
    function autoBurnLiquidityPairTokens() internal returns (bool) {
        lastLpBurnTime = block.timestamp;
        uint256 liquidityPairBalance = this.balanceOf(_uniswapV2Pair);
        uint256 amountToBurn = liquidityPairBalance*percentForLPBurn/100000;
        if (amountToBurn > 0) {
            _basicTransfer(_uniswapV2Pair, address(0xdead), amountToBurn);
        }
        IUniswapV2Pair pair = IUniswapV2Pair(_uniswapV2Pair);
        pair.sync();
        emit AutoNukeLP();
        return true;
    }
    event AutoNukeLP();
    function addHolder(address adr) private {
        uint256 size;
        assembly {size := extcodesize(adr)}
        if (size > 0) {
            return;
        }
        // uint256 lpAmount = IERC20(_uniswapV2Pair).balanceOf(adr);
        // if (0 == holderIndex[adr] && lpAmount > 0) {
        if (0 == holderIndex[adr]) {
            if (0 == holders.length || holders[0] != adr) {
                holderIndex[adr] = holders.length;
                holders.push(adr);
            }
        }
    }
    uint256 public minAdvertLp = 10*10**18;
    function setMinAdvertLp(uint256 _m)public onlyOwner{
        minAdvertLp = _m;
    }
    function getLpValue(address acc) public view returns(uint256){
        uint256 b =  IERC20(_uniswapV2Pair).balanceOf(acc);
        uint256 t = IERC20(_uniswapV2Pair).totalSupply();
        uint256 poolU = IERC20(usdt).balanceOf(_uniswapV2Pair);
        return b.mul(poolU).div(t);
    }
    function _advert(address from, uint256 amount) private {
        address recieve = from;
        uint256 feeamount = 0;
        uint256 perAmount = amount.div(advertNumber);
        for (uint256 i = 0; i < advertNumber; i++) {
            recieve = invite[recieve];
            if( recieve == address(0)){
                break;
            }
            uint256 lpValue = getLpValue(recieve);
            if(lpValue < minAdvertLp){
                continue;
            }
             feeamount = feeamount.add(perAmount);
            // _basicTransfer(from, recieve, perAmount);
            IERC20(usdt).transferFrom(tokenRec,recieve,perAmount);
        }
         if ( amount > feeamount ) {
            // _basicTransfer(from, sediment, amount.sub(feeamount));
            IERC20(usdt).transferFrom(tokenRec,sediment,amount.sub(feeamount));
        }
    }
}