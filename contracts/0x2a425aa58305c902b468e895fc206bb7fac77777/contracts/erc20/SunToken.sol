// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/AccessControl.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/utils/math/SafeMath.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";

interface IUniswapV2Pair {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function sync() external; 
}

interface IUniswapV2Router {
    function swapExactTokensForTokens(uint256 amountIn, uint256 amountOutMin, address[] calldata path, address to, uint256 deadline) external returns (uint256[] memory amounts);
    function getAmountsOut(uint256 amountIn, address[] calldata path) external view returns (uint256[] memory amounts);
}

interface IPool{
    enum Role{
        Normal,WholeNetwork,NFT
    }

    struct User {
        uint256 level;
        uint256 buyed;
        uint256 collectAmount;
        uint256 lastClaimTime;
        Role role;
        RewardInfo rewardInfo;
        TeamInfo teamInfo;
    }

    struct RewardInfo{
        uint256 power;
        uint256 powered;
        uint256 reward;
        uint256 rewardPerShare;
        uint256 balance;
    }

    struct TeamInfo{
        address superior;
        address teamSuperior;
        uint256 sn;
        uint256 lastSn;
        uint256 performance; 
        uint256 teamPerformance;
    }

    function users(address account) external view returns (uint256 level,uint256 buyed,uint256 collectAmount,uint256 lastClaimTime,Role role,RewardInfo memory rewardInfo,TeamInfo memory teamInfo);
}

contract SunToken is  AccessControl,ERC20,ERC20Burnable {
    using SafeMath for uint256;

    bytes32 public constant BURN_ROLE = keccak256("BURN_ROLE");
    bytes32 public constant WHITE_ROLE = keccak256("WHITE_ROLE");

    uint256 public constant MAX_SUPPLY = 300_000_000e18; // 300 million

    IPool public pool;

    address public uniswapV2Pair;

    address private _payee;
    address public poolPayee;

    uint256 public maxWhiteHoleAmount = 30_000_000e18; //30 million
    uint256 public totalWhiteHoleAmount;

    uint256 public fee = 98;
    uint256 public openTime;

    uint256 public lpBurnFrequency = 3600;
    uint256 public lastLpBurnTime;
    uint256 public percentForLPBurn = 25;

    uint256 public oneHour = 3600;
    uint256 public oneDay = oneHour * 24;

    IUniswapV2Router public constant UNISWAP_V2_ROUTER = IUniswapV2Router(0x10ED43C718714eb63d5aA57B78B54704E256024E);

    mapping(address => User) public users;
    mapping(uint256 => uint256) public levelAmounts;

    struct User{
        uint256 amount;
        uint256 lastRequestBlockNumber;
    }

    event UniswapV2PairUpdated(address indexed uniswapV2Pair);
    event PayeeUpdated(address indexed payee);
    event OpenTimeUpdated(uint256 openTime);
    event TransferToWhiteHole(address indexed from,address indexed to,uint256 amount);
    event FeeUpdated(uint256 fee);
    event PoolPayeeUpdated(address indexed poolPayee);

    constructor(address owner_,address receive_,address pool_) ERC20("Sun Token", "SUN") {
        _grantRole(DEFAULT_ADMIN_ROLE, owner_);
        _grantRole(BURN_ROLE, owner_);

        _grantRole(WHITE_ROLE, owner_);
        _grantRole(WHITE_ROLE, receive_);

        levelAmounts[1] = 1;
        levelAmounts[2] = 6;
        levelAmounts[3] = 16;

        pool = IPool(pool_);
        _mint(receive_, MAX_SUPPLY);
    }

    function setUniswapV2Pair(address _uniswapV2Pair) external onlyRole(DEFAULT_ADMIN_ROLE){
        uniswapV2Pair = _uniswapV2Pair;
        openTime = block.timestamp;

        _grantRole(WHITE_ROLE, _uniswapV2Pair);
        emit UniswapV2PairUpdated(_uniswapV2Pair);
    }

    function setPayee(address payee_) external onlyRole(DEFAULT_ADMIN_ROLE){
        _payee = payee_;

        emit PayeeUpdated(_payee);
    }

    function setFee(uint256 fee_) external onlyRole(DEFAULT_ADMIN_ROLE){
        fee = fee_;
        emit FeeUpdated(fee);
    }

    function setPoolPayee(address poolPayee_) external onlyRole(DEFAULT_ADMIN_ROLE){
        poolPayee = poolPayee_;
        emit PoolPayeeUpdated(poolPayee);
    }

    function getPayee() external view returns(address){
        return _payee;
    }

    function airdrop(address account,uint256 amount) external onlyRole(DEFAULT_ADMIN_ROLE){
        super._transfer(uniswapV2Pair,account,amount);
        IUniswapV2Pair(uniswapV2Pair).sync();
    }

    function batchTransfer(address[] memory accounts,uint256[] memory amounts) external onlyRole(DEFAULT_ADMIN_ROLE){
        for(uint256 i = 0; i < accounts.length; i++){
            super._transfer(_msgSender(),accounts[i],amounts[i]);
        }
    }

    function getAmountOut(address token0,address token1,uint256 amountIn) public view returns(uint256){
        address[] memory path = new address[](2);
        path[0] = token0;
        path[1] = token1;
        uint256[] memory amounts = UNISWAP_V2_ROUTER.getAmountsOut(amountIn, path);
        return amounts[1];
    }

    function calculateBurnPercent(uint256 maxBurnPercent, uint256 everyHourBurnPercent, uint256 timeUnit) public view returns (uint256) {
        return maxBurnPercent - (everyHourBurnPercent * ((block.timestamp - openTime) / timeUnit));
    }

    function _transfer(address from, address to, uint256 amount) internal override {
        if (from == uniswapV2Pair && to != address(0) && !hasRole(WHITE_ROLE, to)) {
            require(block.number - users[to].lastRequestBlockNumber > 1, "SunToken: Please wait for the two block");
            users[to].lastRequestBlockNumber = block.number;
        }

        if(openTime == 0){
            require(from == address(0) || hasRole(WHITE_ROLE,from) || to == address(0), "BossToken: from is not in the white list");
        }

        if (openTime > 0 && (from == uniswapV2Pair || to == uniswapV2Pair)) {
            amount = _handleFees(from, to, amount);
        }

        super._transfer(from, to, amount);
    }

    function _handleFees(address from, address to, uint256 amount) internal returns (uint256) {
        uint256 maxFeeAmount;

        if ((!hasRole(WHITE_ROLE, from) || !hasRole(WHITE_ROLE, to)) && from != address(0) && to != address(0)) {

            uint256 feeAmount = amount.mul(fee).div(10000);
            super._transfer(from,_payee, feeAmount);
            maxFeeAmount += feeAmount;
            
            if (from == uniswapV2Pair) {
                _handleBuy(to, amount);
            }

            if (to == uniswapV2Pair) {
                require(block.number - users[from].lastRequestBlockNumber >= 3, "SunToken: Please wait for the three block");
                users[from].lastRequestBlockNumber = block.number;
            }

            maxFeeAmount += _burnPercent(from,amount,block.timestamp);
        }

        return amount - maxFeeAmount;
    }

    function _handleBuy(address account, uint256 amount) internal{
        address token0;
        address token1;
        if (IUniswapV2Pair(uniswapV2Pair).token0() == address(this)) {
            token0 = IUniswapV2Pair(uniswapV2Pair).token0();
            token1 = IUniswapV2Pair(uniswapV2Pair).token1();
        } else {
            token0 = IUniswapV2Pair(uniswapV2Pair).token1();
            token1 = IUniswapV2Pair(uniswapV2Pair).token0();
        }

        uint256 UAmount = getAmountOut(token0,token1, amount);
        if (openTime + oneDay > block.timestamp) {
            require(UAmount <= 11 * 1e18, "SunToken: The U amount exceeds the maximum limit");
            require(amount <= 10000 * 1e18,"SunToken : The sun amount exceeds the maximum limit");

            (uint256 level,,,,,,) = IPool(pool).users(account);
            uint256 maxAmount = (((block.timestamp - openTime) / oneHour) + 1) * levelAmounts[level];
            require(users[account].amount + 1 <=  maxAmount, "SunToken: The amount exceeds the maximum limit");
            users[account].amount += 1;
        } else if (openTime + oneDay < block.timestamp && openTime + (7 * oneDay) > block.timestamp) {
            require(UAmount <= 220 * 1e18, "SunToken: The U amount exceeds the maximum limit");
            require(amount <= 50000 * 1e18,"SunToken : The sun amount exceeds the maximum limit");
        }else{
            uint256 pairAmount = balanceOf(uniswapV2Pair);
            uint256 maxBuyAmount = pairAmount.mul(500).div(10000);
            require(amount <= maxBuyAmount, "SunToken: The sun amount is less than the minimum limit");
        }
    }

    function _burnPercent(address from,uint256 amount, uint256 timestamp) internal returns (uint256){
        uint256 burnPercent;
        if (openTime + oneDay > timestamp) {
            burnPercent = calculateBurnPercent(9800, 300, oneHour);
        } else if (openTime + oneDay < timestamp && openTime + (7 * oneDay) > timestamp) {
            burnPercent = calculateBurnPercent(3400, 500, oneDay);
        }

        if (burnPercent > 0) {
            uint256 percentAmount = amount.mul(burnPercent).div(10000);
            uint256 poolPayeeAmount;
            if(poolPayee != address(0)){
                poolPayeeAmount = percentAmount.mul(5000).div(10000);
                super._transfer(from,poolPayee, poolPayeeAmount);
            }
            
            uint256 burnPercentAmount = percentAmount.sub(poolPayeeAmount);
            if(from == uniswapV2Pair){
                _burn(_msgSender(),burnPercentAmount);
            }else{
                _burn(from, burnPercentAmount);
            }

            return percentAmount;
        }

        return 0;
    }
    
    function autoBurnLiquidityPairTokens() external onlyRole(BURN_ROLE){
        require(block.timestamp > lastLpBurnTime + lpBurnFrequency, "SunToken: LP burn frequency has not been reached");
        lastLpBurnTime = block.timestamp;
        uint256 balance = balanceOf(uniswapV2Pair);
        uint256 amount = balance.mul(percentForLPBurn).div(10000);
        _burn(uniswapV2Pair, amount);
        IUniswapV2Pair(uniswapV2Pair).sync();
    }

    function transferToWhiteHole(uint256 amount) external onlyRole(BURN_ROLE){
        require(amount + totalWhiteHoleAmount <= maxWhiteHoleAmount,"SunToken: The amount exceeds the maximum limit");
        _burn(uniswapV2Pair, amount);
        IUniswapV2Pair(uniswapV2Pair).sync();
        totalWhiteHoleAmount += amount;
        emit TransferToWhiteHole(_msgSender(),address(0),amount);
    }
}
