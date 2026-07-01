// SPDX-License-Identifier: MIT

pragma solidity ^0.8.0;

import "@openzeppelin/contracts/access/Ownable.sol";


contract Allowed is Ownable {
    address[] public allowed;
    modifier onlyAllowed() {
        bool isAllowed = false;
        for (uint i = 0; i < allowed.length; i++) {
            if (allowed[i] == msg.sender) {
                isAllowed = true;
                break;
            }
        }

        require(isAllowed);
        _;
    }

    function setAllowed(address[] calldata newAllowed) public onlyOwner {
        allowed = newAllowed;
    }
}
