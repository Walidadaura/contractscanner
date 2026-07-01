// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IFAIRToken {
    error MaxSupplyExceeded();
    error NotSetupAdmin();
    error NotVault();
    error VaultAlreadySet();
    error ZeroAddress();

    event SetupAdminCleared(address indexed previousSetupAdmin);
    event VaultSet(address indexed vault);
    event VaultMint(address indexed to, uint256 amount);

    function MAX_SUPPLY() external view returns (uint256);
    function setupAdmin() external view returns (address);
    function vault() external view returns (address);
    function totalMinted() external view returns (uint256);

    function setVault(
        address vault_
    ) external;
    function mint(
        address to,
        uint256 amount
    ) external;
}
