// contracts/GLDToken.sol
// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

contract GOLDToken is ERC20, Ownable {
    constructor() ERC20("GOLD", "GOLD") Ownable() {
        _mint(msg.sender, 1000000000e18);
        renounceOwnership();
    }
}
