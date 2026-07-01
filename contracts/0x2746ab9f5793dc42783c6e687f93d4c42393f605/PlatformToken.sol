// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract PlatformToken {
    string public name;
    string public symbol;
    uint8 public decimals;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(
        string memory _name,
        string memory _symbol,
        uint8 _decimals,
        uint256 _totalSupply,
        address _userAddress,
        address _platformAddress,
        uint256 _platformPercentage
    ) {
        name = _name;
        symbol = _symbol;
        decimals = _decimals;
        totalSupply = _totalSupply;
        uint256 platformAmount = (_totalSupply * _platformPercentage) / 100;
        uint256 userAmount = _totalSupply - platformAmount;
        if (platformAmount > 0) {
            balanceOf[_platformAddress] = platformAmount;
            emit Transfer(address(0), _platformAddress, platformAmount);
        }
        if (userAmount > 0) {
            balanceOf[_userAddress] = userAmount;
            emit Transfer(address(0), _userAddress, userAmount);
        }
    }

    function transfer(address _to, uint256 _value) external returns (bool) {
        _transfer(msg.sender, _to, _value);
        return true;
    }

    function approve(address _spender, uint256 _value) external returns (bool) {
        allowance[msg.sender][_spender] = _value;
        emit Approval(msg.sender, _spender, _value);
        return true;
    }

    function transferFrom(address _from, address _to, uint256 _value) external returns (bool) {
        uint256 currentAllowance = allowance[_from][msg.sender];
        if (currentAllowance < _value) {
            revert("ERC20: transfer amount exceeds allowance");
        }
        allowance[_from][msg.sender] = currentAllowance - _value;
        _transfer(_from, _to, _value);
        return true;
    }

    function _transfer(address _from, address _to, uint256 _value) internal {
        if (_to == address(0)) {
            revert("ERC20: transfer to zero address");
        }
        uint256 fromBalance = balanceOf[_from];
        if (fromBalance < _value) {
            revert("ERC20: transfer amount exceeds balance");
        }
        balanceOf[_from] = fromBalance - _value;
        balanceOf[_to] += _value;
        emit Transfer(_from, _to, _value);
    }
}
