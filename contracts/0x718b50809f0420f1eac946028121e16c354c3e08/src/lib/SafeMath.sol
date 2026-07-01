// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

library SafeMath {
    function safeSub(uint256 a, uint256 b) internal pure returns (uint256) {
        unchecked {
            if (a < b) {
                return 0;
            }
            return a - b;
        }
    }

    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }
}
