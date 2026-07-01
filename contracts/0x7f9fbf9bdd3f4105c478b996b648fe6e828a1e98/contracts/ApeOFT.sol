// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.22;

import { Ownable } from "@openzeppelin/contracts/access/Ownable.sol";
import { OFT } from "@layerzerolabs/oft-evm/contracts/OFT.sol";

contract ApeOFT is OFT {
    bool public initialized;

    event InitializeAndMintSupply(address l2LockBox, uint256 initialSupply);

    error AlreadyInitialized();

    constructor(
        string memory _name,
        string memory _symbol,
        address _lzEndpoint,
        address _delegate
    ) OFT(_name, _symbol, _lzEndpoint, _delegate) Ownable(_delegate) {}

    function initialize(address _l2LockBox, uint256 _initialSupply) external onlyOwner() {
        if (initialized) {
            revert AlreadyInitialized();
        }

        initialized = true;
        _mint(_l2LockBox, _initialSupply);
        emit InitializeAndMintSupply(_l2LockBox, _initialSupply);
    }
}