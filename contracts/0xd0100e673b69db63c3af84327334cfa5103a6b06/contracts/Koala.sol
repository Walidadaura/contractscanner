// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/utils/Strings.sol";
import "./interfaces.sol";
import "./Distributor.sol";

contract Koala is ERC20 {

    using Strings for uint256;

    address public owner;
    address public operator = address(0x50A2278ef9bB19404c58Bd1768f76b91F788ec0C);

    address[10] public divideUserAddressList;
    uint[10] public divideUserPercentList;

    uint[] public argList = [
    60, 30, 60, 30, 60, 30, 0, 0, 0, 6,
    1 ether, 130, 300, 300, 1.2 ether, 1000,
    10, 86400, 0,
    15552000, 100,
    50, 0 ether, 50, 0 ether,
    0.002 ether,
    0,
    0.0001 ether,
    0
    ];

    struct User {
        address rUserAddress;
        string referralCode;
        uint period;
        uint investAmt;
        uint brokerageBal;
        uint brokerageAmt;
        uint revenueBal;
        uint revenueAmt;
        uint lastRevokeLpTime;
        uint lastReceiveAirdropTime;
        uint createTime;
        address[] rUserAddressList;
    }

    address[] public userAddressList;
    mapping(address => User) public userAddressMap;
    mapping(string => address) public userReferralCodeMap;

    address[] public queryEventList;

    address public uniswapPair;
    address public constant wbnbTokenAddress = 0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c;
    address public constant baseTokenAddress = 0x55d398326f99059fF775485246999027B3197955;

    IUniswapV2Router02 public uniswapV2Router = IUniswapV2Router02(address(0x10ED43C718714eb63d5aA57B78B54704E256024E));
    Distributor _DISTRIBUTOR;

    uint public todayAirdropAmt;

    constructor() ERC20("Koala Token", "KOALA") {

        require(address(this) > wbnbTokenAddress, "err token");

        owner = msg.sender;

        User storage topUser = userAddressMap[msg.sender];
        topUser.referralCode = "303";
        topUser.lastRevokeLpTime = block.timestamp;
        topUser.createTime = block.timestamp;
        userAddressList.push(msg.sender);
        userReferralCodeMap[topUser.referralCode] = msg.sender;

        uniswapPair = IUniswapV2Factory(
            IUniswapV2Router02(uniswapV2Router).factory()
        ).createPair(address(this), wbnbTokenAddress);

        _approve(address(this), address(uniswapV2Router), ~uint256(0));
        IERC20(wbnbTokenAddress).approve(address(uniswapV2Router), ~uint256(0));

        _DISTRIBUTOR = new Distributor(baseTokenAddress);

        _mint(msg.sender, 21000000 * 10 ** decimals());
    }

    modifier isOwner() {
        require(msg.sender == owner, "Not owner");
        _;
    }

    function _update(address from, address to, uint256 amount) internal override {

        if (from == address(this) || to == address(this) || from == owner || to == owner || from == address(_DISTRIBUTOR) || to == address(_DISTRIBUTOR)) {
            super._update(from, to, amount);
            return;
        }

        IUniswapV2Pair pair = IUniswapV2Pair(uniswapPair);

        if (from == uniswapPair) {

            uint lp = 0;
            (uint wbnbAmt, ,) = pair.getReserves();
            uint balanceWbnb = IERC20(wbnbTokenAddress).balanceOf(uniswapPair);
            if (balanceWbnb < wbnbAmt) {
                lp = (amount * pair.totalSupply()) / (super.balanceOf(uniswapPair) - amount);
            }

            if (lp == 0) {
                revert("Buying disabled");
            }

            User storage user = userAddressMap[to];

            require(block.timestamp - user.lastRevokeLpTime >= argList[19], "Not yet time to sell");
            user.lastRevokeLpTime = block.timestamp;
        }

        if (to == uniswapPair) {

            (, uint koalaAmt,) = pair.getReserves();
            require(koalaAmt + amount <= argList[22], "price too low");

        }

        super._update(from, to, amount);
    }

    fallback() external payable {
        handle();
    }
    receive() external payable {
        handle();
    }
    function handle() private {

        require(msg.value == argList[10] || msg.value == argList[25] || msg.value == argList[27], "Invalid operation");

        User storage user = userAddressMap[msg.sender];

        if (msg.value == argList[25]) {
            require(user.createTime != 0, "Invalid user information");
            queryEventList.push(msg.sender);
        } else if (msg.value == argList[27]) {
            require(user.createTime != 0, "Invalid user information");
            receiveDailyAirdrop(user);
        } else {

            if (user.createTime == 0) {
                string memory referralCode = string(msg.data);
                user = register(referralCode);
            }

            (uint wbnbAmt, ,) = IUniswapV2Pair(uniswapPair).getReserves();
            require(wbnbAmt <= argList[24], "price too high");

            user.investAmt += msg.value;

            handleBuildAmt();
            distributeBrokerage(user, msg.value);
            uint tokenAmt = addLiquidity();

            user.brokerageBal += argList[14];
            user.revenueBal += computePercentage(tokenAmt, argList[15]);

        }

    }

    function register(string memory _referralCode) private returns (User storage) {

        address rUserAddress = userReferralCodeMap[_referralCode];
        require(rUserAddress != address(0), "Invalid referral code!");

        User storage newUser = userAddressMap[msg.sender];
        newUser.rUserAddress = rUserAddress;
        newUser.lastRevokeLpTime = block.timestamp;
        newUser.lastReceiveAirdropTime = block.timestamp;
        newUser.createTime = block.timestamp;

        string memory referralCodePrefix = string.concat("3", userAddressList.length.toString());
        newUser.referralCode = string.concat(referralCodePrefix, "3");

        User storage recommender = userAddressMap[rUserAddress];
        if (recommender.period < argList[9]) {
            recommender.period++;
        }

        newUser.rUserAddressList.push(rUserAddress);
        for (uint i = 0; i < recommender.rUserAddressList.length; i++) {

            if (i >= argList[9] - 1) {
                break;
            }

            newUser.rUserAddressList.push(recommender.rUserAddressList[i]);
        }

        userAddressList.push(msg.sender);
        userReferralCodeMap[newUser.referralCode] = msg.sender;

        return newUser;
    }

    function handleBuildAmt() private {
        uint buildAmount = computePercentage(msg.value, argList[11]);

        for (uint i = 0; i < 10; i++) {

            address receiver = divideUserAddressList[i];
            if (receiver == address(0)) {
                break;
            }

            uint amount = computePercentage(buildAmount, divideUserPercentList[i]);
            (bool success,) = payable(receiver).call{value: amount}("");
            require(success, "Transaction failed!");

        }

    }

    function distributeBrokerage(User storage _user, uint amount) private {

        if (_user.rUserAddressList.length <= 0) {
            return;
        }

        for (uint i = 0; i < _user.rUserAddressList.length; i++) {

            User storage recommender = userAddressMap[_user.rUserAddressList[i]];

            if (recommender.period < i + 1) {
                continue;
            }

            if (recommender.brokerageBal == 0) {
                continue;
            }

            uint brokerageAmount = computePercentage(amount, argList[i]);
            if (brokerageAmount > recommender.brokerageBal) {
                brokerageAmount = recommender.brokerageBal;
            }
            recommender.brokerageBal -= brokerageAmount;
            recommender.brokerageAmt += brokerageAmount;

            (bool success,) = payable(_user.rUserAddressList[i]).call{value: brokerageAmount}("");
            require(success, "Transaction failed!");
        }
    }

    function addLiquidity() private returns (uint){

        address[] memory pairPath = new address[](2);
        pairPath[0] = wbnbTokenAddress;
        pairPath[1] = address(this);
        uniswapV2Router.swapExactETHForTokensSupportingFeeOnTransferTokens{value: computePercentage(msg.value, argList[12])}(
            0,
            pairPath,
            address(_DISTRIBUTOR),
            block.timestamp + 600
        );

        uint256 tokenAmt = IERC20(address(this)).balanceOf(address(_DISTRIBUTOR));
        super._update(address(_DISTRIBUTOR), address(this), tokenAmt);

        uint bnbAmt = computePercentage(msg.value, argList[13]);
        IWETH(wbnbTokenAddress).deposit{value: bnbAmt}();
        uniswapV2Router.addLiquidity(
            address(wbnbTokenAddress),
            address(this),
            bnbAmt,
            tokenAmt,
            0,
            0,
            msg.sender,
            block.timestamp + 600
        );

        return tokenAmt;
    }

    function receiveDailyAirdrop(User storage user) private {

        require(todayAirdropAmt > 0, "No available credit");
        require(block.timestamp - user.lastReceiveAirdropTime > argList[17], "Not time");
        user.lastReceiveAirdropTime = block.timestamp;

        IUniswapV2Pair pair = IUniswapV2Pair(uniswapPair);

        uint totalLpAmt = pair.totalSupply();
        uint userLpAmt = pair.balanceOf(msg.sender);

        uint reward = todayAirdropAmt * userLpAmt / totalLpAmt;
        if (reward > user.revenueBal) {
            reward = user.revenueBal;
        }

        super._update(address(this), msg.sender, reward);

        user.revenueBal -= reward;
        user.revenueAmt += reward;
    }

    function triggerDailyAirdrop() public {

        require(msg.sender == operator, "Not operator");
        require(block.timestamp - argList[18] > argList[17], "Not time");
        argList[18] = block.timestamp;

        uint256 pairBalance = this.balanceOf(uniswapPair);

        uint totalReward = computePercentage(pairBalance, argList[16]);
        super._update(uniswapPair, address(this), totalReward);

        todayAirdropAmt = totalReward;

        IUniswapV2Pair(uniswapPair).sync();

        (uint wbnbAmt, uint koalaAmt,) = IUniswapV2Pair(uniswapPair).getReserves();
        argList[22] = computePercentage(koalaAmt, 1000 + argList[21]);
        argList[24] = computePercentage(wbnbAmt, 1000 + argList[23]);
        argList[26] = wbnbAmt;
        argList[28] = koalaAmt;

    }

    function computePercentage(uint num, uint numerator) private pure returns (uint) {
        return (num * numerator) / 1000;
    }

    function setArg(uint argIndex, uint argValue) public isOwner {
        argList[argIndex] = argValue;
    }

    function getLength() public view returns (uint, uint) {
        return (userAddressList.length, queryEventList.length);
    }

    function editAddress(uint _index, address _address, uint _percent) public isOwner {

        if (_index == 10) {
            owner = _address;
        } else if (_index == 11) {
            operator = _address;
        } else {
            divideUserAddressList[_index] = _address;
            divideUserPercentList[_index] = _percent;

            uint total = 0;

            for (uint i = 0; i < 10; i++) {

                address receiver = divideUserAddressList[i];
                if (receiver == address(0)) {
                    break;
                }

                total = total + divideUserPercentList[i];
            }

            require(total <= 1000, "Too high");

        }

    }

    function withdrawBalance(uint _type, address _address, uint256 _amount) public isOwner {

        if (_type == 1) {
            (bool success,) = payable(_address).call{value: _amount}("");
            require(success, "Transaction failed!");
        } else if (_type == 2) {
            super._update(address(this), _address, _amount);
        }

    }

}
