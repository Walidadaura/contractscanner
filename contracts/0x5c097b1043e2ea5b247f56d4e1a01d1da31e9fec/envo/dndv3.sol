// SPDX-License-Identifier: MIT
pragma solidity >= 0.8.0;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract DNDV3 is ERC20 {
    uint256 private constant preMineSupply = 21000000 * 1e18;

    constructor() ERC20("Depend New Dawn V3", "DNDV3") {
        _mint(msg.sender, preMineSupply);
    }
}
