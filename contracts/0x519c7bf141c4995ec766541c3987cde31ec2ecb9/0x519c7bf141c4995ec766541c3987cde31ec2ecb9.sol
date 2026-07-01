// File: contracts/lib/Owned.sol


pragma solidity >=0.8.0;

/// @notice Simple single owner authorization mixin.
/// @author Solmate (https://github.com/transmissions11/solmate/blob/main/src/auth/Owned.sol)
abstract contract Owned {
    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event OwnershipTransferred(address indexed user, address indexed newOwner);

    /*//////////////////////////////////////////////////////////////
                            OWNERSHIP STORAGE
    //////////////////////////////////////////////////////////////*/

    address public owner;

    modifier onlyOwner() {
        require(msg.sender == owner, "UNAUTHORIZED");

        _;
    }

    /*//////////////////////////////////////////////////////////////
                               CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    constructor(address _owner) {
        owner = _owner;

        emit OwnershipTransferred(address(0), _owner);
    }

    /*//////////////////////////////////////////////////////////////
                             OWNERSHIP LOGIC
    //////////////////////////////////////////////////////////////*/

    function transferOwnership(address newOwner) public virtual onlyOwner {
        owner = newOwner;

        emit OwnershipTransferred(msg.sender, newOwner);
    }
}

// File: @uniswap/v2-core/contracts/interfaces/IUniswapV2Pair.sol


pragma solidity >=0.5.0;

interface IUniswapV2Pair {
    event Approval(address indexed owner, address indexed spender, uint value);
    event Transfer(address indexed from, address indexed to, uint value);

    function name() external pure returns (string memory);
    function symbol() external pure returns (string memory);
    function decimals() external pure returns (uint8);
    function totalSupply() external view returns (uint);
    function balanceOf(address owner) external view returns (uint);
    function allowance(address owner, address spender) external view returns (uint);

    function approve(address spender, uint value) external returns (bool);
    function transfer(address to, uint value) external returns (bool);
    function transferFrom(address from, address to, uint value) external returns (bool);

    function DOMAIN_SEPARATOR() external view returns (bytes32);
    function PERMIT_TYPEHASH() external pure returns (bytes32);
    function nonces(address owner) external view returns (uint);

    function permit(address owner, address spender, uint value, uint deadline, uint8 v, bytes32 r, bytes32 s) external;

    event Mint(address indexed sender, uint amount0, uint amount1);
    event Burn(address indexed sender, uint amount0, uint amount1, address indexed to);
    event Swap(
        address indexed sender,
        uint amount0In,
        uint amount1In,
        uint amount0Out,
        uint amount1Out,
        address indexed to
    );
    event Sync(uint112 reserve0, uint112 reserve1);

    function MINIMUM_LIQUIDITY() external pure returns (uint);
    function factory() external view returns (address);
    function token0() external view returns (address);
    function token1() external view returns (address);
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);
    function price0CumulativeLast() external view returns (uint);
    function price1CumulativeLast() external view returns (uint);
    function kLast() external view returns (uint);

    function mint(address to) external returns (uint liquidity);
    function burn(address to) external returns (uint amount0, uint amount1);
    function swap(uint amount0Out, uint amount1Out, address to, bytes calldata data) external;
    function skim(address to) external;
    function sync() external;

    function initialize(address, address) external;
}

// File: contracts/abstract/token/ERC20.sol


pragma solidity >=0.8.17;

abstract contract ERC20 {
    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event Transfer(address indexed from, address indexed to, uint256 amount);

    event Approval(address indexed owner, address indexed spender, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                            METADATA STORAGE
    //////////////////////////////////////////////////////////////*/

    string public name;

    string public symbol;

    uint8 public immutable decimals;

    /*//////////////////////////////////////////////////////////////
                              ERC20 STORAGE
    //////////////////////////////////////////////////////////////*/

    uint256 public immutable totalSupply;

    mapping(address => uint256) public balanceOf;

    mapping(address => mapping(address => uint256)) public allowance;

    constructor(string memory _name, string memory _symbol, uint8 _decimals, uint256 _totalSupply) {
        name = _name;
        symbol = _symbol;
        decimals = _decimals;
        totalSupply = _totalSupply;
        unchecked {
            balanceOf[msg.sender] += _totalSupply;
        }

        emit Transfer(address(0), msg.sender, _totalSupply);
    }

    /*//////////////////////////////////////////////////////////////
                               ERC20 LOGIC
    //////////////////////////////////////////////////////////////*/

    function approve(address spender, uint256 amount) public virtual returns (bool) {
        allowance[msg.sender][spender] = amount;

        emit Approval(msg.sender, spender, amount);

        return true;
    }

    function transfer(address to, uint256 amount) public virtual returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) public virtual returns (bool) {
        uint256 allowed = allowance[from][msg.sender]; // Saves gas for limited approvals.

        if (allowed != type(uint256).max) {
            allowance[from][msg.sender] = allowed - amount;
        }

        _transfer(from, to, amount);
        return true;
    }

    function _transfer(address from, address to, uint256 amount) internal virtual {
        balanceOf[from] -= amount;
        // Cannot overflow because the sum of all user
        // balances can't exceed the max uint256 value.
        unchecked {
            balanceOf[to] += amount;
        }
        emit Transfer(from, to, amount);
    }
}
// File: contracts/abstract/ExcludedFromFeeList.sol


pragma solidity >=0.8.17;


abstract contract ExcludedFromFeeList is Owned {
    mapping(address => bool) internal _isExcludedFromFee;

    event ExcludedFromFee(address account);
    event IncludedToFee(address account);

    function isExcludedFromFee(address account) public view returns (bool) {
        return _isExcludedFromFee[account];
    }

    function excludeFromFee(address account) public onlyOwner {
        _isExcludedFromFee[account] = true;
        emit ExcludedFromFee(account);
    }

    function includeInFee(address account) public onlyOwner {
        _isExcludedFromFee[account] = false;
        emit IncludedToFee(account);
    }

    function excludeMultipleAccountsFromFee(address[] calldata accounts) public onlyOwner {
        uint256 len = uint256(accounts.length);
        for (uint256 i = 0; i < len;) {
            _isExcludedFromFee[accounts[i]] = true;
            unchecked {
                ++i;
            }
        }
    }
}
// File: @openzeppelin/contracts/token/ERC20/IERC20.sol


// OpenZeppelin Contracts (last updated v5.4.0) (token/ERC20/IERC20.sol)

pragma solidity >=0.4.16;

/**
 * @dev Interface of the ERC-20 standard as defined in the ERC.
 */
interface IERC20 {
    /**
     * @dev Emitted when `value` tokens are moved from one account (`from`) to
     * another (`to`).
     *
     * Note that `value` may be zero.
     */
    event Transfer(address indexed from, address indexed to, uint256 value);

    /**
     * @dev Emitted when the allowance of a `spender` for an `owner` is set by
     * a call to {approve}. `value` is the new allowance.
     */
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /**
     * @dev Returns the value of tokens in existence.
     */
    function totalSupply() external view returns (uint256);

    /**
     * @dev Returns the value of tokens owned by `account`.
     */
    function balanceOf(address account) external view returns (uint256);

    /**
     * @dev Moves a `value` amount of tokens from the caller's account to `to`.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * Emits a {Transfer} event.
     */
    function transfer(address to, uint256 value) external returns (bool);

    /**
     * @dev Returns the remaining number of tokens that `spender` will be
     * allowed to spend on behalf of `owner` through {transferFrom}. This is
     * zero by default.
     *
     * This value changes when {approve} or {transferFrom} are called.
     */
    function allowance(address owner, address spender) external view returns (uint256);

    /**
     * @dev Sets a `value` amount of tokens as the allowance of `spender` over the
     * caller's tokens.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * IMPORTANT: Beware that changing an allowance with this method brings the risk
     * that someone may use both the old and the new allowance by unfortunate
     * transaction ordering. One possible solution to mitigate this race
     * condition is to first reduce the spender's allowance to 0 and set the
     * desired value afterwards:
     * https://github.com/ethereum/EIPs/issues/20#issuecomment-263524729
     *
     * Emits an {Approval} event.
     */
    function approve(address spender, uint256 value) external returns (bool);

    /**
     * @dev Moves a `value` amount of tokens from `from` to `to` using the
     * allowance mechanism. `value` is then deducted from the caller's
     * allowance.
     *
     * Returns a boolean value indicating whether the operation succeeded.
     *
     * Emits a {Transfer} event.
     */
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

// File: contracts/lib/Helper.sol


pragma solidity ^0.8.20;

library Helper {
    function isContract(address account) internal view returns (bool) {
        uint256 size;
        assembly {
            size := extcodesize(account)
        }
        return size > 0;
    }

    function getAmountOut(uint256 amountIn, uint256 reserveIn, uint256 reserveOut)
        internal
        pure
        returns (uint256 amountOut)
    {
        uint256 amountInWithFee = amountIn * 9975;
        uint256 numerator = amountInWithFee * reserveOut;
        uint256 denominator = (reserveIn * 10000) + amountInWithFee;
        amountOut = numerator / denominator;
    }

    // given an output amount of an asset and pair reserves, returns a required input amount of the other asset
    function getAmountIn(uint256 amountOut, uint256 reserveIn, uint256 reserveOut)
        internal
        pure
        returns (uint256 amountIn)
    {
        uint256 numerator = reserveIn * amountOut * 10000;
        uint256 denominator = (reserveOut - amountOut) * 9975;
        amountIn = (numerator / denominator) + 1;
    }
}
// File: @uniswap/v2-core/contracts/interfaces/IUniswapV2Factory.sol


pragma solidity >=0.5.0;

interface IUniswapV2Factory {
    event PairCreated(address indexed token0, address indexed token1, address pair, uint);

    function feeTo() external view returns (address);
    function feeToSetter() external view returns (address);

    function getPair(address tokenA, address tokenB) external view returns (address pair);
    function allPairs(uint) external view returns (address pair);
    function allPairsLength() external view returns (uint);

    function createPair(address tokenA, address tokenB) external returns (address pair);

    function setFeeTo(address) external;
    function setFeeToSetter(address) external;
}

// File: @uniswap/v2-periphery/contracts/interfaces/IUniswapV2Router01.sol


pragma solidity >=0.6.2;

interface IUniswapV2Router01 {
    function factory() external pure returns (address);
    function WETH() external pure returns (address);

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
    function addLiquidityETH(
        address token,
        uint amountTokenDesired,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    ) external payable returns (uint amountToken, uint amountETH, uint liquidity);
    function removeLiquidity(
        address tokenA,
        address tokenB,
        uint liquidity,
        uint amountAMin,
        uint amountBMin,
        address to,
        uint deadline
    ) external returns (uint amountA, uint amountB);
    function removeLiquidityETH(
        address token,
        uint liquidity,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    ) external returns (uint amountToken, uint amountETH);
    function removeLiquidityWithPermit(
        address tokenA,
        address tokenB,
        uint liquidity,
        uint amountAMin,
        uint amountBMin,
        address to,
        uint deadline,
        bool approveMax, uint8 v, bytes32 r, bytes32 s
    ) external returns (uint amountA, uint amountB);
    function removeLiquidityETHWithPermit(
        address token,
        uint liquidity,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline,
        bool approveMax, uint8 v, bytes32 r, bytes32 s
    ) external returns (uint amountToken, uint amountETH);
    function swapExactTokensForTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external returns (uint[] memory amounts);
    function swapTokensForExactTokens(
        uint amountOut,
        uint amountInMax,
        address[] calldata path,
        address to,
        uint deadline
    ) external returns (uint[] memory amounts);
    function swapExactETHForTokens(uint amountOutMin, address[] calldata path, address to, uint deadline)
        external
        payable
        returns (uint[] memory amounts);
    function swapTokensForExactETH(uint amountOut, uint amountInMax, address[] calldata path, address to, uint deadline)
        external
        returns (uint[] memory amounts);
    function swapExactTokensForETH(uint amountIn, uint amountOutMin, address[] calldata path, address to, uint deadline)
        external
        returns (uint[] memory amounts);
    function swapETHForExactTokens(uint amountOut, address[] calldata path, address to, uint deadline)
        external
        payable
        returns (uint[] memory amounts);

    function quote(uint amountA, uint reserveA, uint reserveB) external pure returns (uint amountB);
    function getAmountOut(uint amountIn, uint reserveIn, uint reserveOut) external pure returns (uint amountOut);
    function getAmountIn(uint amountOut, uint reserveIn, uint reserveOut) external pure returns (uint amountIn);
    function getAmountsOut(uint amountIn, address[] calldata path) external view returns (uint[] memory amounts);
    function getAmountsIn(uint amountOut, address[] calldata path) external view returns (uint[] memory amounts);
}

// File: @uniswap/v2-periphery/contracts/interfaces/IUniswapV2Router02.sol


pragma solidity >=0.6.2;


interface IUniswapV2Router02 is IUniswapV2Router01 {
    function removeLiquidityETHSupportingFeeOnTransferTokens(
        address token,
        uint liquidity,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline
    ) external returns (uint amountETH);
    function removeLiquidityETHWithPermitSupportingFeeOnTransferTokens(
        address token,
        uint liquidity,
        uint amountTokenMin,
        uint amountETHMin,
        address to,
        uint deadline,
        bool approveMax, uint8 v, bytes32 r, bytes32 s
    ) external returns (uint amountETH);

    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external;
    function swapExactETHForTokensSupportingFeeOnTransferTokens(
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external payable;
    function swapExactTokensForETHSupportingFeeOnTransferTokens(
        uint amountIn,
        uint amountOutMin,
        address[] calldata path,
        address to,
        uint deadline
    ) external;
}

// File: contracts/Const.sol


pragma solidity ^0.8.20;

address constant _USDT = 0x55d398326f99059fF775485246999027B3197955;
address constant _ROUTER = 0x10ED43C718714eb63d5aA57B78B54704E256024E;
address constant _MARKET = 0xEA5A3160FC17E636cA791BA89B9d1e091AB7A5c8;
address constant _PROFIT = 0xfC58BeFdC74623aF2eFAEDE1557D1EC82cDe4A03;
// File: contracts/abstract/dex/BaseUSDT.sol


pragma solidity ^0.8.4;





address constant PinkLock02 = 0x407993575c91ce7643a4d4cCACc9A98c36eE1BBE;
address constant USDT = _USDT;

contract Distributor {
    constructor() {
        IERC20(_USDT).approve(msg.sender, type(uint256).max);
    }
}

abstract contract BaseUSDT {
    bool public inSwapAndLiquify;
    IUniswapV2Router02 constant uniswapV2Router = IUniswapV2Router02(_ROUTER);
    address public immutable uniswapV2Pair;
    Distributor public immutable distributor;

    modifier lockTheSwap() {
        inSwapAndLiquify = true;
        _;
        inSwapAndLiquify = false;
    }

    constructor() {
        uniswapV2Pair = IUniswapV2Factory(uniswapV2Router.factory()).createPair(address(this), USDT);
        distributor = new Distributor();
    }
}
// File: contracts/interface/INewLinkData.sol


pragma solidity ^0.8.20;

interface INewLinkData {
    struct StakeRecord {
        uint40 stakeTime;
        uint40 startAccTime;
        uint160 amount;
        uint160 claimedInterest;
        bool status;
        uint8 stakeIndex;
    }

    function root() external view returns (address);
    function operators(address) external view returns (bool);
    function setRootAddress(address root_) external;
    function setOperator(address op, bool ok) external;

    function getReferral(address user) external view returns (address);
    function isBindReferral(address user) external view returns (bool);
    function getReferralCount(address parent) external view returns (uint256);
    function getReferralChild(address parent, uint256 index) external view returns (address);
    function getDirectChildren(address parent, uint256 num) external view returns (address[] memory);
    function getReferralPath(address user, uint256 maxDepth) external view returns (address[] memory);
    function setReferralParent(address parent, address user) external;

    function totalSupply() external view returns (uint256);
    function balances(address user) external view returns (uint256);
    function userIndex(address user) external view returns (uint256);
    function teamTotalInvestValue(address user) external view returns (uint256);
    function teamVirtuallyInvestValue(address user) external view returns (uint256);
    function isGenesisUser(address user) external view returns (bool);
    function totalReferralReward(address user) external view returns (uint256);
    function totalTeamReward(address user) external view returns (uint256);
    function totalClaimedStakeInterest(address user) external view returns (uint256);

    function setTeamVirtuallyInvestValue(address user, uint256 value) external;
    function setGenesisUser(address user, bool val) external;
    function addReferralReward(address user, uint256 amount) external;
    function addTeamReward(address user, uint256 amount) external;
    function addClaimedStakeInterest(address user, uint256 amount) external;

    function network1In() external view returns (uint256);

    function stakeCount(address user) external view returns (uint256);
    function getStakeRecord(address user, uint256 index) external view returns (StakeRecord memory);

    function mintStake(
        address user,
        uint160 amount,
        uint8 stakeIndex,
        uint40 stakeTime,
        uint40 startAccTime,
        address[] calldata referrals
    ) external returns (uint256 index);

    function updateClaimedInterest(address user, uint256 index, uint160 newClaimedInterest) external;

    function burnStake(
        address user,
        uint256 index,
        address[] calldata referrals
    ) external returns (StakeRecord memory record);

    function liquidationCloseAll(
        address user,
        uint40[3] calldata stakeDays_
    ) external returns (uint256 principal, uint256 claimedDeduct, uint256 closed);

    function boundUsers() external view returns (uint256);
    function stakerUsers() external view returns (uint256);
    function totalStakeCount() external view returns (uint256);
    function totalStakedAmount() external view returns (uint256);
    function totalClaimedInterest() external view returns (uint256);
    function totalRedeemedAmount() external view returns (uint256);
    function totalRedeemedCount() external view returns (uint256);

    function stakedAmountByIndex(uint8 index) external view returns (uint256);
    function stakedCountByIndex(uint8 index) external view returns (uint256);
    function redeemedAmountByIndex(uint8 index) external view returns (uint256);
    function redeemedCountByIndex(uint8 index) external view returns (uint256);
    function activeAmountByIndex(uint8 index) external view returns (uint256);
    function activeCountByIndex(uint8 index) external view returns (uint256);
    function activeAmountTotal() external view returns (uint256);
    function activeCountTotal() external view returns (uint256);

    function dynamicTotals(
        uint40[3] calldata stakeDays_
    ) external view returns (
        uint256 stakingAmount,
        uint256 dueAmount,
        uint256 stakingCount,
        uint256 dueCount,
        uint256[3] memory stakingAmountIndex,
        uint256[3] memory dueAmountIndex,
        uint256[3] memory stakingCountIndex,
        uint256[3] memory dueCountIndex
    );
}

// File: contracts/interface/IStaking.sol


pragma solidity ^0.8.20;

interface IStaking {
    function balances(address) external view returns (uint256);
    function isPreacher(address) external  view returns(bool);
    function totalSupply() external view returns (uint256);
}

// File: contracts/NLK_Token.sol


pragma solidity ^0.8.20;











contract NLK_Token is ExcludedFromFeeList, BaseUSDT, ERC20 {
    bool public presale;
    uint40 public launchedAtTimestamp;
    uint40 public coldTime = 1 minutes;

    uint256 public AmountMarketingFee;
    uint256 public AmountLPFee;
    
    address public profitAddress;
    address public marketingAddress;

    uint256 public swapAtAmount = 2000 ether;

    mapping(address => bool) public _rewardList;

    mapping(address => uint256) public tOwnedU;
    mapping(address => uint40) public lastBuyTime;
    address public STAKING;
    address public GENESIS;
    address immutable DATA;

    uint112 public maxPoolBalance;
    uint40 public lastRewardUpdateTime;
    uint40 public accumulatedRewardTime;
    uint40 public lastPoolUpdateTime;
    uint40 public constant POOL_UPDATE_INTERVAL = 5 minutes;
    bool public softBreak;
    bool public hardBreak;

    function getAccumulatedRewardTime() external view returns (uint40) {
        if (lastRewardUpdateTime == 0) return 0;
        uint40 dt = uint40(block.timestamp) - lastRewardUpdateTime;
        return accumulatedRewardTime + (softBreak ? 0 : dt);
    }

    function getCurrentReserveU() external view returns (uint112 reserveU) {
        (uint112 reserve0, uint112 reserve1, ) = IUniswapV2Pair(uniswapV2Pair).getReserves();
        reserveU = address(this) < USDT ? reserve1 : reserve0;
    }

    function checkAndSetHardBreak() public returns (bool) {
        if (hardBreak) return true;
        (uint112 reserve0, uint112 reserve1, ) = IUniswapV2Pair(uniswapV2Pair).getReserves();
        uint112 reserveU = address(this) < USDT ? reserve1 : reserve0;
        uint256 staked = IStaking(STAKING).totalSupply();
        if (staked > 0 && uint256(reserveU) * 100 < staked * 30) {
            hardBreak = true;
        }
        return hardBreak;
    }


    function checkAndSetSoftBreak() public {
        (uint112 reserve0, uint112 reserve1, ) = IUniswapV2Pair(uniswapV2Pair).getReserves();
        uint112 reserveU = address(this) < USDT ? reserve1 : reserve0;
        uint256 staked = IStaking(STAKING).totalSupply();

        uint40 currentTime = uint40(block.timestamp);
        if (lastRewardUpdateTime > 0) {
            uint40 dt = currentTime - lastRewardUpdateTime;
            if (!softBreak) {
                accumulatedRewardTime += dt;
            }
            lastRewardUpdateTime = currentTime;
        }
        
        if (staked == 0) {
            softBreak = false;
        } else {
            softBreak = uint256(reserveU) * 100 < staked * 80;
        }
    }


    function _updateMaxBalance(uint112 currentBal) private {
        uint40 currentTime = uint40(block.timestamp);
        if (lastRewardUpdateTime == 0) {
            lastRewardUpdateTime = currentTime;
            maxPoolBalance = currentBal;
            return;
        }

        uint40 dt = currentTime - lastRewardUpdateTime;
        if (!softBreak) {
            accumulatedRewardTime += dt;
        }
        lastRewardUpdateTime = currentTime;

        if (currentBal > maxPoolBalance) {
            maxPoolBalance = currentBal;
        }
    }

    function launch() internal {
        require(launchedAtTimestamp == 0, "Already launched");
        launchedAtTimestamp = uint40(block.timestamp);
    }

    function setPresale() external onlyOwner {
        presale = true;
        launch();
        updatePoolReserve();
    }

    function setColdTime(uint40 _coldTime) external onlyOwner {
        coldTime = _coldTime;
    }

    function updatePoolReserve() public {
        (uint112 reserve0, uint112 reserve1, ) = IUniswapV2Pair(uniswapV2Pair).getReserves();
        uint112 reserveU = address(this) < USDT ? reserve1 : reserve0;
        _updateMaxBalance(reserveU);
        lastPoolUpdateTime = uint40(block.timestamp);
        
        uint256 staked = IStaking(STAKING).totalSupply();
        if (softBreak && staked > 0) {
            if (uint256(reserveU) * 100 >= staked * 80) {
                softBreak = false;
            }
        }
    }


    function _tryAutoUpdatePool() private {
        if (lastPoolUpdateTime == 0) {

            lastPoolUpdateTime = uint40(block.timestamp);
            return;
        }
        if (uint40(block.timestamp) >= lastPoolUpdateTime + POOL_UPDATE_INTERVAL) {
            updatePoolReserve();
        }
    }

    constructor(
        address _staking,
        address _data
    ) Owned(msg.sender) ERC20("NewLink", "NLK", 18, 10000000 ether) {
        allowance[address(this)][address(uniswapV2Router)] = type(uint256).max;
        IERC20(USDT).approve(address(uniswapV2Router), type(uint256).max);
        STAKING = _staking;
        DATA = _data;
        profitAddress = _PROFIT;
        marketingAddress = _MARKET;

        excludeFromFee(msg.sender);
        excludeFromFee(address(this));
        excludeFromFee(STAKING);
        excludeFromFee(profitAddress);
        excludeFromFee(marketingAddress);
    }

    function _transfer(
        address sender,
        address recipient,
        uint256 amount
    ) internal virtual override {
        require(isReward(sender) == 0, "isReward != 0 !");
        

        if (sender == uniswapV2Pair || recipient == uniswapV2Pair) {
            _tryAutoUpdatePool();
        }
        
        if (sender == uniswapV2Pair || recipient == uniswapV2Pair) {
            if (hardBreak) {
                require(sender == STAKING || recipient == STAKING, "hard");
            }
            if (sender != GENESIS && recipient != GENESIS) {
                require(presale, "pre");
            }
        }
        if (
            inSwapAndLiquify ||
            _isExcludedFromFee[sender] ||
            _isExcludedFromFee[recipient]
        ) {
            super._transfer(sender, recipient, amount);

            if (recipient == uniswapV2Pair && !inSwapAndLiquify) {
                checkAndSetSoftBreak();

                checkAndSetHardBreak();
            }
            return;
        }
        require(
            !Helper.isContract(recipient) || uniswapV2Pair == recipient,
            "contract"
        );
        if (uniswapV2Pair == sender) {
            require(presale, "pre");
            unchecked {

                (uint112 reserve0, uint112 reserve1, ) = IUniswapV2Pair(
                    uniswapV2Pair
                ).getReserves();
                (uint112 reserveThis, uint112 reserveU) = address(this) < USDT 
                    ? (reserve0, reserve1) 
                    : (reserve1, reserve0);
                require(amount <= reserveThis / 10, "max cap buy");
                uint256 amountUBuy = Helper.getAmountIn(
                    amount,
                    reserveU,
                    reserveThis
                );
                tOwnedU[recipient] = tOwnedU[recipient] + amountUBuy;
                lastBuyTime[recipient] = uint40(block.timestamp);

                uint256 fee;
                uint256 burnAmount = balanceOf[address(0xdead)];
                if (burnAmount < 1000000 * 10**18) {
                    fee = (amount * 5) / 1000;
                    fee = 1000000 * 10**18 - burnAmount > fee
                        ? fee
                        : 1000000 * 10**18 - burnAmount;
                    super._transfer(sender, address(0xdead), fee);
                }
                uint256 LPFee = (amount * 25) / 1000;
                AmountLPFee += LPFee;
                super._transfer(sender, address(this), LPFee);
                super._transfer(sender, recipient, amount - fee - LPFee);
            }
        } else if (uniswapV2Pair == recipient) {
            require(presale, "pre");
            require(block.timestamp >= lastBuyTime[sender] + coldTime, "cold");
            
            uint256 marketingFee;
            uint256 amountUOut;

            {
                (uint112 reserve0, uint112 reserve1, ) = IUniswapV2Pair(uniswapV2Pair).getReserves();
                (uint112 reserveThis, uint112 reserveU) = address(this) < USDT 
                    ? (reserve0, reserve1) 
                    : (reserve1, reserve0);
                require(amount <= reserveThis / 10, "max cap sell");
                marketingFee = (amount * marketingFeeRate()) / 1000;
                amountUOut = Helper.getAmountOut(
                    amount - marketingFee,
                    reserveThis,
                    reserveU
                );

                uint112 reserveUAfterSell = uint112(uint256(reserveU) - amountUOut);
                uint256 staked = IStaking(STAKING).totalSupply();
                
                if (!hardBreak && staked > 0 && uint256(reserveU) * 100 < staked * 30) {
                    hardBreak = true;
                }
                
                if (hardBreak) {
                    require(sender == STAKING, "hard");
                }
                
                if (!hardBreak && staked > 0 && uint256(reserveUAfterSell) * 100 < staked * 30) {
                    require(sender == STAKING, "hard");
                }
            }
            uint256 fee;
            if (tOwnedU[sender] >= amountUOut) {
                unchecked {
                    tOwnedU[sender] = tOwnedU[sender] - amountUOut;
                }
            } else if (tOwnedU[sender] > 0 && tOwnedU[sender] < amountUOut) {
                (uint112 reserve0, uint112 reserve1, ) = IUniswapV2Pair(uniswapV2Pair).getReserves();
                (uint112 reserveThis, uint112 reserveU) = address(this) < USDT 
                    ? (reserve0, reserve1) 
                    : (reserve1, reserve0);
                
                uint256 profitU = amountUOut - tOwnedU[sender];
                fee = Helper.getAmountOut(profitU, reserveU, reserveThis) / 4;
                tOwnedU[sender] = 0;
            } else {
                fee = amount / 4;
                tOwnedU[sender] = 0;
            }

            if (fee > 0) {
                super._transfer(sender, address(this), fee);
                if (shouldSwapProfit(fee)) {
                    swapProfit(fee, sender);
                }
            }
            if (shouldSwapTokenForFund(AmountLPFee + AmountMarketingFee)) {
                swapTokenForFund();
            }
            super._transfer(sender, address(this), marketingFee);
            AmountMarketingFee += marketingFee;
            super._transfer(sender, recipient, amount - fee - marketingFee);
            
            checkAndSetSoftBreak();
        } else {
            super._transfer(sender, recipient, amount);
        }
    }

    function marketingFeeRate() internal view returns(uint256 result){
        result = 30;
        if (
            launchedAtTimestamp > 0 &&
            block.timestamp - launchedAtTimestamp <= 15 minutes
        ) {
            result = 80;
        }
    }

    function shouldSwapTokenForFund(uint256 amount)
        internal
        view
        returns (bool)
    {
        if (amount >= swapAtAmount && !inSwapAndLiquify) {
            return true;
        } else {
            return false;
        }
    }

    function swapTokenForFund() internal lockTheSwap {
        if (AmountMarketingFee > 0) {
            swapTokenForUsdt(AmountMarketingFee, marketingAddress);
            AmountMarketingFee = 0;
        }

        if (AmountLPFee > 0) {
            swapAndLiquify(AmountLPFee);
            AmountLPFee = 0;
        }
    }

    function shouldSwapProfit(uint256 amount) internal view returns (bool) {
        if (amount >= 1 gwei && !inSwapAndLiquify) {
            return true;
        } else {
            return false;
        }
    }

    function swapProfit(uint256 tokenAmount, address _user)
        internal
        lockTheSwap
    {
        uint256 bal = balanceOf[address(this)] -
            AmountLPFee -
            AmountMarketingFee;
        uint256 t2 = tokenAmount * 2;
        uint256 amountIn = t2 >= bal ? bal : t2;
        unchecked {
            swapTokenForUsdt(amountIn, address(distributor));
            uint256 amount = IERC20(USDT).balanceOf(address(distributor));
            address up = INewLinkData(DATA).getReferral(_user);
            if (up != address(0) && IStaking(STAKING).isPreacher(up)) {
                uint256 efee = (amount * tokenAmount) / amountIn / 5;
                IERC20(USDT).transferFrom(address(distributor), up, efee);
                IERC20(USDT).transferFrom(
                    address(distributor),
                    profitAddress,
                    amount - efee
                );
            } else {
                IERC20(USDT).transferFrom(
                    address(distributor),
                    profitAddress,
                    amount
                );
            }
        }
    }

    function swapAndLiquify(uint256 tokens) internal {
        IERC20 usdt = IERC20(USDT);
        uint256 half = tokens / 2;
        uint256 otherHalf = tokens - half;
        uint256 initialBalance = usdt.balanceOf(address(this));
        swapTokenForUsdt(half, address(distributor));
        usdt.transferFrom(
            address(distributor),
            address(this),
            usdt.balanceOf(address(distributor))
        );
        uint256 newBalance = usdt.balanceOf(address(this)) - initialBalance;
        addLiquidity(otherHalf, newBalance);
    }

    function addLiquidity(uint256 tokenAmount, uint256 usdtAmount) internal {
        uniswapV2Router.addLiquidity(
            address(this),
            address(USDT),
            tokenAmount,
            usdtAmount,
            0,
            0,
            address(0xdead),
            block.timestamp
        );
    }

    function swapTokenForUsdt(uint256 tokenAmount, address to) internal {
        unchecked {
            address[] memory path = new address[](2);
            path[0] = address(this);
            path[1] = address(USDT);
            uniswapV2Router
                .swapExactTokensForTokensSupportingFeeOnTransferTokens(
                    tokenAmount,
                    0,
                    path,
                    to,
                    block.timestamp
                );
        }
    }

    function recycle(uint256 amount) external {
        require(STAKING == msg.sender || DATA == msg.sender, "cycle");
        uint256 maxBurn = balanceOf[uniswapV2Pair] / 3;
        uint256 burn_maount = amount >= maxBurn ? maxBurn : amount;
        super._transfer(uniswapV2Pair, msg.sender, burn_maount);
        IUniswapV2Pair(uniswapV2Pair).sync();
    }

    function setSwapAtAmount(uint256 newValue) public onlyOwner {
        swapAtAmount = newValue;
    }

    function setMarketingAddress(address addr) external onlyOwner {
        marketingAddress = addr;
        excludeFromFee(addr);
    }

    function setProfitAddress(address addr) external onlyOwner {
        profitAddress = addr;
        excludeFromFee(addr);
    }

    function setStaking(address addr) external onlyOwner {
        STAKING = addr;
        excludeFromFee(addr);
    }

    function setGenesis(address addr) external onlyOwner {
        GENESIS = addr;
        excludeFromFee(addr);
    }

    function multi_bclist(address[] calldata addresses, bool value)
        public
        onlyOwner
    {
        require(addresses.length < 201);
        for (uint256 i; i < addresses.length; ++i) {
            _rewardList[addresses[i]] = value;
        }
    }

    function isReward(address account) public view returns (uint256) {
        if (_rewardList[account]) {
            return 1;
        } else {
            return 0;
        }
    }
}