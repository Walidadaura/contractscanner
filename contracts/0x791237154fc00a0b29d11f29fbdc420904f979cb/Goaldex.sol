// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract GoalDex is ERC20, ERC20Burnable, Ownable {
    uint256 public constant BURN_RATE = 10;
    uint256 public constant TAX_DENOMINATOR = 1000;
    string public constant PROTOCOL_VERSION = "1.0.0";
    address public dexPair;
    
    mapping(address => bool) public isWhitelistedContract;
    
    uint256 public immutable restrictionEndTime;

    event WhitelistedContractUpdated(address indexed contractAddress, bool status);

    constructor() 
        ERC20("GoalDEX", "GOLD") 
        Ownable(msg.sender)
    {
        _mint(msg.sender, 5555555 * 10 ** decimals());
        
        restrictionEndTime = block.timestamp + 730 days; 
    }

    function setDexPair(address _pair) external onlyOwner {
        dexPair = _pair;
    }

    function setWhitelistedContract(address _contract, bool _status) external onlyOwner {
        isWhitelistedContract[_contract] = _status;
        emit WhitelistedContractUpdated(_contract, _status);
    }

    function _update(address from, address to, uint256 value) internal virtual override(ERC20) {
        
        if (from == dexPair && block.timestamp < restrictionEndTime) {
            require(
                isWhitelistedContract[to] || to == owner(), 
                "GOLD: Only authorized contracts can buy for the first 2 years"
            );
        }

        uint256 burnAmount = 0;

        if (from != address(0) && to != address(0)) {
            burnAmount = (value * BURN_RATE) / TAX_DENOMINATOR;
        }

        if (burnAmount > 0) {
            super._update(from, to, value - burnAmount);
            super._update(from, address(0), burnAmount);
        } else {
            super._update(from, to, value);
        }
    }
}