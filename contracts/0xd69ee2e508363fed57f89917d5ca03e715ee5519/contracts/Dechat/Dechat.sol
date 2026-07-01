// SPDX-License-Identifier: SimPL-2.0
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract Dechat is ERC20{ 

    constructor(string memory name_, string memory symbol_, uint total) ERC20(name_, symbol_) {
        _mint(msg.sender, 10 ** decimals() * total);
    }

}