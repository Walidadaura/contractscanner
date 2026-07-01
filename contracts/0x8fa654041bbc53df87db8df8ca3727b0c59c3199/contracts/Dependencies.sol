// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

/**
 * @title Dependencies
 * @author SO Simulation Team
 * @notice 合约依赖库，包含 ERC20、Ownable、EnumerableSet、UD60x18 等基础实现
 * @dev 本文件包含项目所需的基础接口和抽象合约实现：
 *      - IERC20 和 ERC20 实现
 *      - Ownable 权限管理
 *      - EnumerableSet 可枚举集合
 *      - UD60x18 定点数学库
 *      - Uniswap V2 接口
 *      - 推荐关系接口
 * 
 * @custom:note 这些实现是为了避免外部依赖，确保合约的独立性和可部署性
 */

// ==================== ERC20 ====================
/**
 * @title IERC20
 * @notice ERC20 代币标准接口
 */
interface IERC20 {
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    function totalSupply() external view returns (uint256);
    function balanceOf(address account) external view returns (uint256);
    function transfer(address to, uint256 value) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
    function approve(address spender, uint256 value) external returns (bool);
    function transferFrom(address from, address to, uint256 value) external returns (bool);
}

/**
 * @title ERC20
 * @notice ERC20 代币标准实现
 * @dev 实现了 ERC20 标准的所有必需功能
 */
abstract contract ERC20 is IERC20 {
    mapping(address => uint256) private _balances;
    mapping(address => mapping(address => uint256)) private _allowances;
    uint256 private _totalSupply;
    string private _name;
    string private _symbol;

    constructor(string memory name_, string memory symbol_) {
        _name = name_;
        _symbol = symbol_;
    }

    function name() public view returns (string memory) { return _name; }
    function symbol() public view returns (string memory) { return _symbol; }
    function decimals() public pure returns (uint8) { return 18; }
    function totalSupply() public view override returns (uint256) { return _totalSupply; }
    function balanceOf(address account) public view override returns (uint256) { return _balances[account]; }
    function allowance(address owner, address spender) public view override returns (uint256) { return _allowances[owner][spender]; }

    function transfer(address to, uint256 value) public override returns (bool) {
        address owner = msg.sender;
        _transfer(owner, to, value);
        return true;
    }

    function approve(address spender, uint256 value) public override returns (bool) {
        address owner = msg.sender;
        _approve(owner, spender, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value) public override returns (bool) {
        address spender = msg.sender;
        _spendAllowance(from, spender, value);
        _transfer(from, to, value);
        return true;
    }

    function _transfer(address from, address to, uint256 value) internal {
        _update(from, to, value);
    }

    function _update(address from, address to, uint256 amount) internal virtual {
        if (from == address(0)) {
            _totalSupply += amount;
        } else {
            uint256 fromBalance = _balances[from];
            require(fromBalance >= amount, "ERC20: transfer amount exceeds balance");
            unchecked { _balances[from] = fromBalance - amount; }
        }

        if (to == address(0)) {
            _totalSupply -= amount;
        } else {
            unchecked { _balances[to] += amount; }
        }

        emit Transfer(from, to, amount);
    }

    function _mint(address to, uint256 amount) internal {
        _update(address(0), to, amount);
    }

    function _approve(address owner, address spender, uint256 value) internal {
        _allowances[owner][spender] = value;
        emit Approval(owner, spender, value);
    }

    function _spendAllowance(address owner, address spender, uint256 value) internal {
        uint256 currentAllowance = allowance(owner, spender);
        if (currentAllowance != type(uint256).max) {
            require(currentAllowance >= value, "ERC20: insufficient allowance");
            unchecked { _approve(owner, spender, currentAllowance - value); }
        }
    }
}

// ==================== Ownable ====================
/**
 * @title Ownable
 * @notice 所有权管理抽象合约
 * @dev 提供合约所有权转移和 onlyOwner 修饰符
 */
abstract contract Ownable {
    address private _owner;
    event OwnershipTransferred(address indexed previousOwner, address indexed newOwner);
    constructor(address initialOwner) { _transferOwnership(initialOwner); }
    modifier onlyOwner() { _checkOwner(); _; }
    function owner() public view returns (address) { return _owner; }
    function _checkOwner() internal view { require(owner() == msg.sender, "Ownable: caller is not the owner"); }
    function _transferOwnership(address newOwner) internal { address oldOwner = _owner; _owner = newOwner; emit OwnershipTransferred(oldOwner, newOwner); }
}

// ==================== UD60x18 ====================
type UD60x18 is uint256;
function ud(uint256 x) pure returns (UD60x18) { return UD60x18.wrap(x); }
function unwrap(UD60x18 x) pure returns (uint256) { return UD60x18.unwrap(x); }

library UD60x18Math {
    uint256 internal constant SCALE = 1e18;
    function mul(UD60x18 x, UD60x18 y) internal pure returns (UD60x18) {
        unchecked {
            return UD60x18.wrap((UD60x18.unwrap(x) * UD60x18.unwrap(y)) / SCALE);
        }
    }
    function div(UD60x18 x, UD60x18 y) internal pure returns (UD60x18) {
        unchecked {
            return UD60x18.wrap((UD60x18.unwrap(x) * SCALE) / UD60x18.unwrap(y));
        }
    }
    function sub(UD60x18 x, UD60x18 y) internal pure returns (UD60x18) {
        unchecked {
            return UD60x18.wrap(UD60x18.unwrap(x) - UD60x18.unwrap(y));
        }
    }
    function powu(UD60x18 x, uint256 exp) internal pure returns (UD60x18) {
        UD60x18 result = UD60x18.wrap(SCALE);
        UD60x18 base = x;
        uint256 e = exp;
        while (e != 0) {
            if (e & 1 == 1) {
                result = mul(result, base);
            }
            e >>= 1;
            if (e != 0) {
                base = mul(base, base);
            }
        }
        return result;
    }
}

// ==================== EnumerableSet ====================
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
        }
        return false;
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
        }
        return false;
    }

    function _contains(Set storage set, bytes32 value) private view returns (bool) {
        return set._indexes[value] != 0;
    }

    function _length(Set storage set) private view returns (uint256) {
        return set._values.length;
    }

    function _at(Set storage set, uint256 index) private view returns (bytes32) {
        return set._values[index];
    }

    function _values(Set storage set) private view returns (bytes32[] memory) {
        return set._values;
    }

    struct AddressSet {
        Set _inner;
    }

    function add(AddressSet storage set, address value) internal returns (bool) {
        return _add(set._inner, bytes32(uint256(uint160(value))));
    }

    function remove(AddressSet storage set, address value) internal returns (bool) {
        return _remove(set._inner, bytes32(uint256(uint160(value))));
    }

    function contains(AddressSet storage set, address value) internal view returns (bool) {
        return _contains(set._inner, bytes32(uint256(uint160(value))));
    }

    function length(AddressSet storage set) internal view returns (uint256) {
        return _length(set._inner);
    }

    function at(AddressSet storage set, uint256 index) internal view returns (address) {
        return address(uint160(uint256(_at(set._inner, index))));
    }

    function values(AddressSet storage set) internal view returns (address[] memory) {
        bytes32[] memory store = _values(set._inner);
        address[] memory result;
        assembly {
            result := store
        }
        return result;
    }
}

// ==================== Distributor ====================
contract Distributor {
    constructor(address[] memory tokens) {
        IERC20(tokens[0]).approve(msg.sender, type(uint256).max);
    }
}

// ==================== Uniswap Interfaces ====================
interface IUniswapV2Factory {
    function getPair(address tokenA, address tokenB) external view returns (address pair);
    function createPair(address tokenA, address tokenB) external returns (address pair);
    function feeTo() external view returns (address);
}

interface IUniswapV2Router01 {
    function factory() external pure returns (address);
    function WETH() external pure returns (address);
    function getAmountsOut(uint amountIn, address[] calldata path) external view returns (uint[] memory amounts);
    function getAmountsIn(uint amountOut, address[] calldata path) external view returns (uint[] memory amounts);
    function swapTokensForExactTokens(
        uint amountOut,
        uint amountInMax,
        address[] calldata path,
        address to,
        uint deadline
    ) external returns (uint[] memory amounts);
}

interface IUniswapV2Router02 is IUniswapV2Router01 {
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

interface IUniswapV2Pair {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);
    function price0CumulativeLast() external view returns (uint);
    function price1CumulativeLast() external view returns (uint);
    function kLast() external view returns (uint);
    function totalSupply() external view returns (uint);
    function balanceOf(address owner) external view returns (uint);
    function sync() external;
}

// ==================== Math ====================
library Math {
    function sqrt(uint256 x) internal pure returns (uint256) {
        if (x == 0) return 0;
        uint256 z = (x + 1) / 2;
        uint256 y = x;
        while (z < y) {
            y = z;
            z = (x / z + z) / 2;
        }
        return y;
    }
    function mulDiv(uint256 a, uint256 b, uint256 denominator) internal pure returns (uint256) {
        return (a * b) / denominator;
    }
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
    function min256(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}

// ==================== IReferral ====================
interface IReferral {
    event BindReferral(address indexed user, address parent);
    function getReferral(address _address) external view returns (address);
    function isBindReferral(address _address) external view returns (bool);
    function getReferralCount(address _address) external view returns (uint256);
    function bindReferral(address _referral, address _user) external;
    function getReferrals(address _address, uint256 _num) external view returns (address[] memory);
    function getDirectReferrals(address account) external view returns (address[] memory);
    function getRootAddress() external view returns (address);
}
