// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import { IFAIRToken } from "./interfaces/IFAIRToken.sol";

contract FAIRToken is IFAIRToken {
    uint256 public constant MAX_SUPPLY = 21_000_000 ether;

    string public name;
    string public symbol;
    uint8 public constant decimals = 18;

    address public override setupAdmin;
    address public override vault;

    uint256 public totalSupply;
    uint256 public override totalMinted;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 amount);
    event Approval(address indexed owner, address indexed spender, uint256 amount);

    error InsufficientBalance();
    error InsufficientAllowance();

    constructor(
        string memory name_,
        string memory symbol_
    ) {
        if (bytes(name_).length == 0 || bytes(symbol_).length == 0) revert ZeroAddress();
        setupAdmin = msg.sender;
        name = name_;
        symbol = symbol_;
    }

    function setVault(
        address vault_
    ) external override {
        if (vault != address(0)) revert VaultAlreadySet();
        if (msg.sender != setupAdmin) revert NotSetupAdmin();
        if (vault_ == address(0)) revert ZeroAddress();

        vault = vault_;
        address previousSetupAdmin = setupAdmin;
        setupAdmin = address(0);

        emit SetupAdminCleared(previousSetupAdmin);
        emit VaultSet(vault_);
    }

    function mint(
        address to,
        uint256 amount
    ) external override {
        if (msg.sender != vault) revert NotVault();
        if (to == address(0)) revert ZeroAddress();
        if (totalMinted + amount > MAX_SUPPLY) revert MaxSupplyExceeded();

        totalSupply += amount;
        totalMinted += amount;
        balanceOf[to] += amount;

        emit VaultMint(to, amount);
        emit Transfer(address(0), to, amount);
    }

    function approve(
        address spender,
        uint256 amount
    ) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(
        address to,
        uint256 amount
    ) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(
        address from,
        address to,
        uint256 amount
    ) external returns (bool) {
        uint256 allowed = allowance[from][msg.sender];
        if (allowed != type(uint256).max) {
            if (allowed < amount) revert InsufficientAllowance();
            allowance[from][msg.sender] = allowed - amount;
            emit Approval(from, msg.sender, allowance[from][msg.sender]);
        }

        _transfer(from, to, amount);
        return true;
    }

    function _transfer(
        address from,
        address to,
        uint256 amount
    ) internal {
        if (to == address(0)) revert ZeroAddress();
        if (balanceOf[from] < amount) revert InsufficientBalance();

        balanceOf[from] -= amount;
        balanceOf[to] += amount;

        emit Transfer(from, to, amount);
    }
}
