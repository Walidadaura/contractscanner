// SPDX-License-Identifier: Apache-2.0
pragma solidity ^0.6.12;

import "@openzeppelin/contracts/token/ERC20/ERC20Burnable.sol";

contract MultiBridgeToken is ERC20Burnable {
    uint256 constant private SUPPLY = 5100000 * 10**18; //5.1 mil

    constructor(
    )
        public
        ERC20(
            "MultiBridge Token",
            "BRIDGE"
        )
    {
        _mint(msg.sender, SUPPLY);
    }
}