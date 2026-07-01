// SPDX-License-Identifier: MIT
// Compatible with OpenZeppelin Contracts ^5.6.0
pragma solidity ^0.8.27;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract GesetzlosBelfast is ERC20 {
    constructor(address recipient) ERC20("Gesetzlos Belfast", "GB") {
        _mint(recipient, 6102026 * 10 ** decimals());
    }
}
