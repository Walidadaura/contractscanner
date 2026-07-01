// SPDX-License-Identifier: BUSL-1.1

pragma solidity 0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";
import {VRFD20} from "./Consumer.sol";

contract LotteryToken is IERC20, IERC20Metadata, Ownable {
    address private _defaultFeeReceiver;
    VRFD20 private _consumer;

    struct ExcludedFrom {
        bool participation;
        bool fee;
    }

    mapping(address => uint256) private _balances;
    mapping(address => mapping(address => uint256)) private _allowances;
    mapping(address => ExcludedFrom) private _excludedFrom;

    string private _name = "Lottery Token";
    string private _symbol = "LOT";
    uint8 private _decimals = 9;

    uint256 private _totalSupply = 1_000_000_000 * 10 ** _decimals;
    uint256 private _lotteryTriggerThreshold = 1_000_000 * 10 ** _decimals;
    uint256 private _lotteryParticipationThreshold = 20_000 * 10 ** _decimals;

    bool private _pendingRequest = false;

    mapping(address => uint256) private _participantsIndex;
    address[] private _participants;

    // 50 = 5%
    uint256 private constant PERCENTAGE_DENOMINATOR = 1000;
    uint256 private _lotteryFee = 50;
    uint256 private _defaultFee = 20;

    modifier onlyConsumer {
        require(msg.sender == address(_consumer), "LOT: caller is not the consumer");
        _;
    }

    modifier onlyOwnerOrContract {
        require(msg.sender == address(this) || msg.sender == owner());
        _;
    }

    event LotteryWin(address indexed winner, uint256 amount, uint256 timestamp);
    event ExcludedFromLottery(address account, bool newState);
    event ExcludedFromFee(address account, bool newState);
    event LotteryFeeUpdated(uint256 newFee);
    event DefaultFeeUpdated(uint256 newFee);
    event DefaultFeeReceiverUpdated(address newReceiver);
    event ConsumerUpdated(address newConsumer);
    event TriggerThresholdUpdated(uint256 newThreshold);
    event ParticipationThresholdUpdated(uint256 newThreshold);

    constructor(
        address vrfCoordinator,
        bytes32 keyHash,
        uint256 subscriptionID,
        address initialDefaultFeeReceiver
    ) Ownable(msg.sender) {
        require(vrfCoordinator != address(0), "LOT: vrf coordinator can't be zero address");
        require(initialDefaultFeeReceiver != address(0), "LOT: staking wallet can't be zero address");

        _consumer = new VRFD20(vrfCoordinator, keyHash, subscriptionID, address(this));
        _defaultFeeReceiver = initialDefaultFeeReceiver;

        // blocked index 0 for participants
        _addParticipant(address(0));

        _excludedFrom[owner()] = ExcludedFrom(true, true);
        _excludedFrom[address(this)] = ExcludedFrom(true, true);

        _balances[owner()] = _totalSupply;

        emit Transfer(address(0), owner(), _totalSupply);
    }

    function name() external view override returns (string memory) {
        return _name;
    }

    function symbol() external view override returns (string memory) {
        return _symbol;
    }

    function decimals() external view override returns (uint8) {
        return _decimals;
    }

    function totalSupply() external view override returns (uint256) {
        return _totalSupply;
    }

    function balanceOf(
        address account
    ) public view override returns (uint256) {
        return _balances[account];
    }

    function transfer(
        address to,
        uint256 value
    ) external override returns (bool) {
        address owner = _msgSender();
        _transfer(owner, to, value);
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
        uint256 value
    ) external override returns (bool) {
        address owner = _msgSender();
        _approve(owner, spender, value);
        return true;
    }

    function transferFrom(
        address from,
        address to,
        uint256 value
    ) external override returns (bool) {
        address spender = _msgSender();
        _spendAllowance(from, spender, value);
        _transfer(from, to, value);
        return true;
    }

    function increaseAllowance(
        address spender,
        uint256 addedValue
    ) external returns (bool) {
        address owner = _msgSender();
        _approve(owner, spender, allowance(owner, spender) + addedValue);
        return true;
    }

    function decreaseAllowance(
        address spender,
        uint256 subtractedValue
    ) external returns (bool) {
        address owner = _msgSender();
        uint256 currentAllowance = allowance(owner, spender);
        require(currentAllowance >= subtractedValue, "ERC20: decreased allowance below zero");
        unchecked {
            _approve(owner, spender, currentAllowance - subtractedValue);
        }

        return true;
    }

    function _approve(
        address owner,
        address spender,
        uint256 value
    ) private {
        require(owner != address(0), "LOT: approve from the zero address");
        require(spender != address(0), "LOT: approve to the zero address");

        _allowances[owner][spender] = value;
        emit Approval(owner, spender, value);
    }

    function _spendAllowance(
        address owner,
        address spender,
        uint256 value
    ) private {
        uint256 currentAllowance = allowance(owner, spender);
        if (currentAllowance != type(uint256).max) {
            require(currentAllowance >= value, "LOT: insufficient allowance");
            unchecked {
                _approve(owner, spender, currentAllowance - value);
            }
        }
    }

    function _transfer(
        address from,
        address to,
        uint256 value
    ) private {
        require(from != address(0), "ERC20: transfer from the zero address");
        require(to != address(0), "ERC20: transfer to the zero address");
        require(_balances[from] >= value, "ERC20: transfer value exceeds balance");

        uint256 remainingValue = value;

        if (!isExcludedFromFee(from)) {
            uint256 lotteryFeePart = value * _lotteryFee / PERCENTAGE_DENOMINATOR;
            _balances[address(this)] += lotteryFeePart;
            remainingValue -= lotteryFeePart;

            uint256 stakingFeePart = value * _defaultFee / PERCENTAGE_DENOMINATOR;
            _balances[_defaultFeeReceiver] += stakingFeePart;
            remainingValue -= stakingFeePart;
        }

        unchecked {
            uint256 newBalanceOfSender = _balances[from] -= value;
            _updateParticipation(from, newBalanceOfSender);

            uint256 newBalanceOfReceiver = _balances[to] += remainingValue;
            _updateParticipation(to, newBalanceOfReceiver);
        }

        if (!_pendingRequest && balanceOf(address(this)) >= _lotteryTriggerThreshold) {
            _pendingRequest = true;
            _consumer.request();
        }

        emit Transfer(from, to, remainingValue);
    }

    function _updateParticipation(
        address account,
        uint256 balance
    ) private {
        if (isExcludedFromLottery(account)) return;
        uint256 index = _participantsIndex[account];

        if (index != 0 && balance < _lotteryParticipationThreshold) {
            _removeParticipant(account, index);
        } else if (index == 0 && balance >= _lotteryParticipationThreshold) {
            _addParticipant(account);
        }
    }

    function _addParticipant(
        address account
    ) private {
        _participants.push(account);
        _participantsIndex[account] = _participants.length - 1;
    }

    function _removeParticipant(
        address account,
        uint256 index
    ) private {
        require(index < _participants.length, "LOT: invalid index");
        delete _participantsIndex[account];

        if (index != _participants.length - 1) {
            _participants[index] = _participants[_participants.length - 1];
            _participantsIndex[_participants[index]] = index;
        }
        _participants.pop();
    }

    function draw(uint256 randomNumber) external onlyConsumer {
        require(_participants.length > 1, "LOT: not enough participants");
        uint256 randomIndex = randomNumber % (_participants.length - 1) + 1;
        address winner = _participants[randomIndex];

        unchecked {
            _balances[address(this)] -= _lotteryTriggerThreshold;
            _balances[winner] += _lotteryTriggerThreshold;
        }

        _pendingRequest = false;

        emit Transfer(address(this), winner, _lotteryTriggerThreshold);
        emit LotteryWin(winner, _lotteryTriggerThreshold, block.timestamp);
    }

    function getConsumerAddress() external view returns (address) {
        return address(_consumer);
    }

    function defaultFeeReceiver() external view returns (address) {
        return _defaultFeeReceiver;
    }

    function triggerThreshold() external view returns (uint256) {
        return _lotteryTriggerThreshold;
    }

    function participationThreshold() external view returns (uint256) {
        return _lotteryParticipationThreshold;
    }

    function totalParticipants() external view returns (uint256) {
        return _participants.length - 1;
    }

    function lotteryFee() external view returns (uint256) {
        return _lotteryFee;
    }

    function defaultFee() external view returns (uint256) {
        return _defaultFee;
    }

    function totalFee() public view returns (uint256) {
        return _lotteryFee + _defaultFee;
    }

    function percentageTillDraw() external view returns (uint256) {
        // denominator is 10000 to keep 2 decimal precision
        return balanceOf(address(this)) * 10000 / _lotteryTriggerThreshold;
    }

    function isEligibleForLottery(
        address account
    ) external view returns (bool) {
        return _participantsIndex[account] != 0;
    }

    function isExcludedFromLottery(
        address account
    ) public view returns (bool) {
        return _excludedFrom[account].participation;
    }

    function isExcludedFromFee(
        address account
    ) public view returns (bool) {
        return _excludedFrom[account].fee;
    }

    function excludeFromEverything(
        address account,
        bool newState
    ) public onlyOwner {
        excludeFromLottery(account, newState);
        excludeFromFee(account, newState);
    }

    function excludeFromLottery(
        address account,
        bool newState
    ) public onlyOwnerOrContract {
        require(account != address(0), "LOT: can't exclude zero address");
        _excludedFrom[account].participation = newState;

        if (newState) {
            uint256 index = _participantsIndex[account];

            if (index != 0) {
                _removeParticipant(account, index);
            }
        } else {
            if (balanceOf(account) >= _lotteryParticipationThreshold) {
                _addParticipant(account);
            }
        }

        emit ExcludedFromLottery(account, newState);
    }

    function excludeFromFee(
        address account,
        bool newState
    ) public onlyOwnerOrContract {
        require(account != address(0), "LOT: can't exclude zero address");
        _excludedFrom[account].fee = newState;
        emit ExcludedFromFee(account, newState);
    }

    function setLotteryFee(
        uint8 newFee
    ) external onlyOwner {
        _lotteryFee = newFee;
        require(totalFee() <= 150, "LOT: total fee can't exceed 15%");
        emit LotteryFeeUpdated(newFee);
    }

    function setDefaultFee(
        uint8 newFee
    ) external onlyOwner {
        _defaultFee = newFee;
        require(totalFee() <= 150, "LOT: total fee can't exceed 15%");
        emit DefaultFeeUpdated(newFee);
    }

    function setDefaultFeeReceiver(
        address newReceiver
    ) external onlyOwner {
        require(newReceiver != address(0), "LOT: staking wallet can't be zero address");
        excludeFromEverything(_defaultFeeReceiver, false);
        excludeFromEverything(newReceiver, true);
        _defaultFeeReceiver = newReceiver;
        emit DefaultFeeReceiverUpdated(newReceiver);
    }

    function setConsumer(
        address newConsumer
    ) external onlyOwner {
        require(newConsumer != address(0), "LOT: consumer can't be zero address");
        require(newConsumer != address(_consumer), "LOT: consumer can't be the same");
        require(newConsumer.code.length > 0, "LOT: consumer must be a contract");

        _consumer = VRFD20(newConsumer);
        emit ConsumerUpdated(newConsumer);
    }

    function setTriggerThreshold(
        uint256 newThreshold
    ) external onlyOwner {
        require(newThreshold >= (_totalSupply / 100_000), "LOT: threshold can't be lower than 0.001%");
        require(newThreshold <= (_totalSupply / 100), "LOT: threshold can't exceed 1% of total supply");
        _lotteryTriggerThreshold = newThreshold;
        emit TriggerThresholdUpdated(newThreshold);
    }

    function setParticipationThreshold(
        uint256 newThreshold
    ) external onlyOwner {
        require(newThreshold >= (1 * 10 ** _decimals), "LOT: threshold can't be lower than 1 LOT");
        require(newThreshold <= (_totalSupply / 100), "LOT: threshold can't exceed 1% of total supply");
        _lotteryParticipationThreshold = newThreshold;
        emit ParticipationThresholdUpdated(newThreshold);
    }

    /**
     * @notice Emergency function to retry a VRF request when the original fulfillment definitely failed
     * @dev Should ONLY be used as absolute last resort when:
     * - Original VRF fulfillRandomWords definitely reverted/failed
     * - Reasonable time has passed (>1 hour) since original request
     * - Transaction logs confirm the failure
     *
     * WARNING: Improper use could result in:
     * - Multiple pending VRF requests
     * - Unnecessary gas costs
     * - Potential contract state issues
     */
    function retryPendingRequest() external onlyOwner {
        require(_pendingRequest, "LOT: no pending request");
        require(balanceOf(address(this)) >= _lotteryTriggerThreshold, "LOT: balance is below threshold");
        _consumer.request();
    }
}
