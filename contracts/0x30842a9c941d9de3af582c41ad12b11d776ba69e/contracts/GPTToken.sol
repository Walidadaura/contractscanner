// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Votes.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";


contract GPTToken is ERC20Burnable, ERC20Votes, ERC20Permit, Ownable {
    uint256 constant maxSupply = 1e27; // 1 billion

    // constructor
    constructor(address _recipient) ERC20("QnA3.AI Token", "GPT") ERC20Permit("QnA3.AI Token") Ownable(msg.sender){
        _mint(_recipient, maxSupply );
    }

    function _update(address from, address to, uint256 value)
        internal
        override(ERC20, ERC20Votes)
    {
        super._update(from, to, value);
    }

    function nonces(address owner) public view virtual override(ERC20Permit, Nonces) returns (uint256) {
        return super.nonces(owner);
    }

    function _maxSupply() internal pure override returns (uint256) {
        return maxSupply;
    }        
}