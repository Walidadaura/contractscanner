// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

import {Owned} from "solmate-6.8.0/src/auth/Owned.sol";
import {BaseUSDT} from "./token/dex/BaseUSDT.sol";
import {_USDT} from "./token/constant.sol";
import {IERC20} from "@openzeppelin-contracts-5.0.2/token/ERC20/IERC20.sol";

abstract contract LpDividendUSDT is Owned, BaseUSDT {
    uint256 private constant _LP_SUB_MINT_NUMERATOR = 5;
    uint256 private constant _LP_SUB_MINT_DENOMINATOR = 100_000;

    mapping(address => bool) public isDividendExempt;
    mapping(address => bool) public isInShareholders;
    uint32 public minPeriod = 3 minutes;
    uint32 public lastLPFeefenhongTime;
    uint32 distributorGasForLp = 50_0000;
    address[] public shareholders;
    uint32 public currentIndex;
    mapping(address => uint256) public shareholderIndexes;
    uint256 public minDistribution = 0.01 ether;
    uint256 public usdtLastDividendBalance;

    uint256 public totalLPAmount;
    mapping(address => UserInfo) public _userInfo;

    struct UserInfo {
        uint160 lpAmount;
        bool preLP;
        uint32 lastAddLPTime;
    }

    constructor() {
        isDividendExempt[address(0)] = true;
        isDividendExempt[address(0xdead)] = true;
    }

    function _dividendStage() internal view virtual returns (uint8) {
        return 1;
    }

    function _realSubToken() internal view virtual returns (address) {
        return address(0);
    }

    //—————————————————————— owner function ——————————————————————//

    function excludeFromDividend(address account) external onlyOwner {
        isDividendExempt[account] = true;
    }

    function setMinPeriod(uint32 _minPeriod) external onlyOwner {
        minPeriod = _minPeriod;
    }

    function setMinDistribution(uint256 _minDistribution) external onlyOwner {
        minDistribution = _minDistribution;
    }

    function setDistributorGasForLp(uint32 _distributorGasForLp) external onlyOwner {
        distributorGasForLp = _distributorGasForLp;
    }

    function mintLPAmount(address account, uint256 lpAmount, bool preLP) public onlyOwner {
        _userInfo[account].preLP = preLP;
        _mintLp(account, lpAmount);
    }

    function burnLPAmount(address account, uint256 lpAmount, bool preLP) public onlyOwner {
        _userInfo[account].preLP = preLP;
        _burnLp(account, lpAmount);
    }

    function burnMyLP() public {
        uint256 amount = _userInfo[msg.sender].lpAmount;
        require(amount > 0, "lp min");
        _burnLp(msg.sender, amount);
    }

    struct Users {
        address account;
        uint256 bal;
    }

    function initLPAmounts(Users[] calldata users, bool preLP, address pairadder) public onlyOwner {
        uint256 len = users.length;
        address account;
        uint256 lpAmount;
        for (uint256 i; i < len;) {
            account = users[i].account;
            lpAmount = users[i].bal;

            _userInfo[account].preLP = preLP;
            _mintLp(account, lpAmount);
            IERC20(pairadder).transferFrom(msg.sender, account, lpAmount);
            unchecked {
                ++i;
            }
        }
    }

    //—————————————————————— owner function ——————————————————————//
    function _mintLp(address user, uint256 lpAmount) internal {
        if (!isDividendExempt[user]) {
            totalLPAmount += lpAmount;
            _userInfo[user].lpAmount += uint160(lpAmount);
            _userInfo[user].lastAddLPTime = uint32(block.timestamp);
            if (!isInShareholders[user]) {
                addShareholder(user);
                isInShareholders[user] = true;
            }
        }
    }

    function _burnLp(address user, uint256 lpAmount) internal {
        require(_userInfo[user].lpAmount >= lpAmount, "lp min");
        require(_userInfo[user].lastAddLPTime != uint32(block.timestamp), "lp error");
        totalLPAmount -= lpAmount;
        _userInfo[user].lpAmount -= uint160(lpAmount);
        if (_userInfo[user].lpAmount < 10) {
            _userInfo[user].lpAmount = 0;
        }
        if (_userInfo[user].lpAmount == 0 && isInShareholders[user]) {
            removeShareholder(user);
            isInShareholders[user] = false;
        }
    }

    function dividendToUsersLp() public {
        if (_dividendStage() == 2) {
            _dividendRealSubToken(_realSubToken());
        } else {
            _dividendUsdt();
        }
    }

    function _dividendUsdt() internal {
        uint256 nowBalance = IERC20(_USDT).balanceOf(address(this));
        uint256 pool = nowBalance > usdtLastDividendBalance ? nowBalance - usdtLastDividendBalance : 0;
        if (
            pool >= minDistribution && shareholders.length > 0
                && uint256(lastLPFeefenhongTime) + uint256(minPeriod) <= block.timestamp
        ) {
            _processLpMint(distributorGasForLp, pool);
            usdtLastDividendBalance = IERC20(_USDT).balanceOf(address(this));
            lastLPFeefenhongTime = uint32(block.timestamp);
        }
    }

    function _dividendRealSubToken(address token) internal {
        uint256 pool = IERC20(token).balanceOf(address(this));
        if (
            pool >= minDistribution && shareholders.length > 0
                && uint256(lastLPFeefenhongTime) + uint256(minPeriod) <= block.timestamp
        ) {
            _processLpTransfer(distributorGasForLp, pool, token);
            lastLPFeefenhongTime = uint32(block.timestamp);
        }
    }

    function addShareholder(address shareholder) private {
        shareholderIndexes[shareholder] = shareholders.length;
        shareholders.push(shareholder);
    }

    function removeShareholder(address shareholder) internal {
        address lastLPHolder = shareholders[shareholders.length - 1];
        uint256 holderIndex = shareholderIndexes[shareholder];
        shareholders[holderIndex] = lastLPHolder;
        shareholderIndexes[lastLPHolder] = holderIndex;
        shareholders.pop();
    }

    function _processLpMint(uint256 gas, uint256 pool) private {
        uint256 shareholderCount = shareholders.length;

        uint256 gasUsed = 0;
        uint256 gasLeft = gasleft();

        uint256 iterations = 0;
        uint256 theLpTotalSupply = totalLPAmount;

        while (gasUsed < gas && iterations < shareholderCount) {
            if (currentIndex >= shareholderCount) {
                currentIndex = 0;
            }
            address theHolder = shareholders[currentIndex];
            uint256 holderLpAmount = _userInfo[theHolder].lpAmount;
            uint256 usdtShare;
            unchecked {
                usdtShare = (pool * holderLpAmount) / theLpTotalSupply;
            }
            if (usdtShare > 0) {
                uint256 subAmount = usdtShare * _LP_SUB_MINT_DENOMINATOR / _LP_SUB_MINT_NUMERATOR;
                if (subAmount > 0) {
                    lpSubToken.mint(theHolder, subAmount);
                }
            }
            unchecked {
                ++currentIndex;
                ++iterations;
                gasUsed += gasLeft - gasleft();
                gasLeft = gasleft();
            }
        }
    }

    function _processLpTransfer(uint256 gas, uint256 pool, address token) private {
        uint256 shareholderCount = shareholders.length;

        uint256 gasUsed = 0;
        uint256 gasLeft = gasleft();

        uint256 iterations = 0;
        uint256 theLpTotalSupply = totalLPAmount;

        while (gasUsed < gas && iterations < shareholderCount) {
            if (currentIndex >= shareholderCount) {
                currentIndex = 0;
            }
            address theHolder = shareholders[currentIndex];
            uint256 holderLpAmount = _userInfo[theHolder].lpAmount;
            uint256 share;
            unchecked {
                share = (pool * holderLpAmount) / theLpTotalSupply;
            }
            if (share > 0) {
                IERC20(token).transfer(theHolder, share);
            }
            unchecked {
                ++currentIndex;
                ++iterations;
                gasUsed += gasLeft - gasleft();
                gasLeft = gasleft();
            }
        }
    }
}
