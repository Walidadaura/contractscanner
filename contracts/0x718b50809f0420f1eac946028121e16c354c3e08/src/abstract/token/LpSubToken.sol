// SPDX-License-Identifier: MIT
pragma solidity ^0.8.4;

contract LpSubToken {
    event Transfer(address indexed from, address indexed to, uint256 amount);

    string public constant name = unicode"moon通证";
    string public constant symbol = unicode"moon通证";
    uint8 public constant decimals = 18;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;

    address public immutable minter;

    constructor(address _minter) {
        minter = _minter;
    }

    function mint(address to, uint256 amount) external {
        require(msg.sender == minter, "not minter");
        unchecked {
            totalSupply += amount;
            balanceOf[to] += amount;
        }
        emit Transfer(address(0), to, amount);
    }
}
