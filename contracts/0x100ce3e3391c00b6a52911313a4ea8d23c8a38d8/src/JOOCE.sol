// SPDX-License-Identifier: BUSL-1.1
pragma solidity 0.8.28;

import {ERC20} from "solady/tokens/ERC20.sol";

/// @title JOOCE ERC-20 Token
contract JOOCE is ERC20 {
    /// @notice Total number of tokens in circulation
    uint256 private constant SUPPLY = 10_000_000_000 ether;

    constructor(address bro) {
        assert(keccak256(bytes(name())) == _constantNameHash());

        _mint(bro, SUPPLY);
    }

    /// @notice EIP-20 token name for this token
    function name() public pure override returns (string memory) {
        return "JOOCE";
    }

    /// @notice EIP-20 token symbol for this token
    function symbol() public pure override returns (string memory) {
        return "JOOCE";
    }

    function _constantNameHash() internal pure override returns (bytes32) {
        return 0x7db7d83e00501e0c7d317a6587345293cb1179df0d260cafbde2af4f1a2b41e2;
    }
}
