// SPDX-License-Identifier: MIT
//  _______ _    _ ______  __      ______ _____ _____  
// |__   __| |  | |  ____| \ \    / / __ \_   _|  __ \ 
//    | |  | |__| | |__     \ \  / / |  | || | | |  | |
//    | |  |  __  |  __|     \ \/ /| |  | || | | |  | |
//    | |  | |  | | |____     \  / | |__| || |_| |__| |
//    |_|  |_|  |_|______|     \/   \____/_____|_____/ 
                                                                                                       
pragma solidity ^0.8.13;

import {ERC20} from "./solmate/tokens/ERC20.sol";
import {Owned} from "./solmate/auth/Owned.sol";
import {Entropy} from "./Entropy.sol";

contract TheVoid is ERC20, Owned {
  constructor(address deployer, uint256 supply) ERC20("The Void", "VOID", 18) Owned(msg.sender) {
    _mint(deployer, supply);
  }

  function renounceOwnership() external onlyOwner {
    transferOwnership(address(0));
  }
}