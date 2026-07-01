// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {ERC20Permit} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Permit.sol";
import {ERC20Burnable} from "@openzeppelin/contracts/token/ERC20/extensions/ERC20Burnable.sol";

/// @title MachimaToken
/// @notice Standard ERC20 token for Machima launches
/// @dev Includes permit for gasless approvals and burn functionality
contract MachimaToken is ERC20, ERC20Permit, ERC20Burnable {
    
    /// @notice The address that deployed this token (for reference)
    address public immutable deployer; // clankNow

    /// @notice The timestamp when the pool for this token was deployed
    uint256 public poolDeploymentTime;

    /// @param name_ Token name
    /// @param symbol_ Token symbol
    /// @param supply_ Total supply (minted to recipient)
    /// @param recipient_ Address to receive the minted tokens
    constructor(
        string memory name_,
        string memory symbol_,
        uint256 supply_,
        address recipient_
    ) ERC20(name_, symbol_) ERC20Permit(name_) {
        deployer = recipient_;
        _mint(recipient_, supply_);
    }

    /// @notice Set the pool deployment time (callable only once by deployer)
    /// @param timestamp The pool deployment timestamp
    function setPoolDeploymentTime(uint256 timestamp) external {
        require(msg.sender == deployer, "Only deployer");
        require(poolDeploymentTime == 0, "Already set");
        poolDeploymentTime = timestamp;
    }
}

