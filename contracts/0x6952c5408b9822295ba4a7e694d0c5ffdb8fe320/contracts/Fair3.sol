// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/utils/Pausable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract Fair3 is ERC20, Ownable, Pausable {
    mapping(address => bool) public whitelist;

    event WhitelistAdded(address indexed account);
    event WhitelistRemoved(address indexed account);

    constructor() ERC20("Fair and Free", "FAIR3") Ownable(msg.sender) {
        whitelist[msg.sender] = true;
        _pause();
    }

    function pause() public onlyOwner {
        _pause();
    }

    function unpause() public onlyOwner {
        _unpause();
    }

    function mint(address to, uint256 amount) public onlyOwner {
        _mint(to, amount);
    }

    function addWhitelist(address account) public onlyOwner {
        whitelist[account] = true;
        emit WhitelistAdded(account);
    }

    function removeWhitelist(address account) public onlyOwner {
        whitelist[account] = false;
        emit WhitelistRemoved(account);
    }

    function transfer(
        address to,
        uint256 value
    ) public virtual override returns (bool) {
        if (paused()) {
            require(whitelist[msg.sender], "can't transfer");
        }
        return super.transfer(to, value);
    }

    function transferFrom(
        address from,
        address to,
        uint256 value
    ) public virtual override returns (bool) {
        if (paused()) {
            require(whitelist[msg.sender], "can't transfer");
        }
        return super.transferFrom(from, to, value);
    }
}