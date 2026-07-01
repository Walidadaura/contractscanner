// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

contract HoloToken is ERC20, AccessControl {
    // Role Definitions
    bytes32 public constant ADMIN_ROLE = keccak256("ADMIN_ROLE");
    bytes32 public constant PAUSER_ROLE = keccak256("PAUSER_ROLE");
    bytes32 public constant MINTER_ROLE = keccak256("MINTER_ROLE");

    // The absolute maximum number of tokens that can ever exist.
    uint256 private constant MAX_SUPPLY = 2_048_000_000 * (10 ** 18);

    // Flag to enable or disable all token transfers (except for exempt addresses).
    bool public transfersEnabled = false;
    // Mapping of whitelisted addresses that are exempt from transfer restrictions.
    mapping(address => bool) public transferWhitelist;

    event TokensMinted(
        address indexed minter,
        address indexed to,
        uint256 amount
    );
    event TransfersEnabledChanged(bool status);
    event AddressWhitelistChanged(address indexed addr, bool status);
    event AdminStatusChanged(address indexed admin, bool status);

    // --- Constructor ---

    /**
     * @dev Initializes the contract, setting the token name, symbol, and owner.
     * The deployer is set as the initial owner, minter, and whitelisted address.
     */
    constructor(
        address initialAdmin,
        address initialPauser
    ) ERC20("Holoworld AI", "HOLO") {
        require(
            initialAdmin != address(0),
            "HoloToken: initialAdmin address is the zero address"
        );
        require(
            initialPauser != address(0),
            "HoloToken: initialPauser address is the zero address"
        );
        // Grant the deployer the default admin role, which can manage other roles.
        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);

        // Grant specific roles to the initial addresses provided.
        _grantRole(ADMIN_ROLE, initialAdmin);
        _grantRole(PAUSER_ROLE, initialPauser);

        _setRoleAdmin(ADMIN_ROLE, DEFAULT_ADMIN_ROLE);
        _setRoleAdmin(MINTER_ROLE, ADMIN_ROLE);
        // The PAUSER_ROLE is self-managed.
        _setRoleAdmin(PAUSER_ROLE, PAUSER_ROLE);
    }

    // --- Role Management Functions ---

    /**
     * @dev Grants or revokes minting rights. Only callable by ADMIN_ROLE.
     * @param minterAddress The address to update.
     * @param status True to grant minting rights, false to revoke.
     */
    function updateMinter(
        address minterAddress,
        bool status
    ) public onlyRole(ADMIN_ROLE) {
        require(
            minterAddress != address(0),
            "HoloToken: Minter address is the zero address"
        );
        if (status) {
            _grantRole(MINTER_ROLE, minterAddress);
        } else {
            _revokeRole(MINTER_ROLE, minterAddress);
        }
    }

    /**
     * @dev Grants or revokes admin rights. Only callable by DEFAULT_ADMIN_ROLE (deployer).
     * This function makes the DEFAULT_ADMIN_ROLE truly effective.
     */
    function updateAdmin(
        address adminAddress,
        bool status
    ) public onlyRole(DEFAULT_ADMIN_ROLE) {
        require(
            adminAddress != address(0),
            "HoloToken: Admin address is the zero address"
        );
        if (status) {
            _grantRole(ADMIN_ROLE, adminAddress);
        } else {
            _revokeRole(ADMIN_ROLE, adminAddress);
        }
        emit AdminStatusChanged(adminAddress, status);
    }

    // --- Operational Control Functions ---
    /**
     * @dev Sets the transfer mode. Only callable by PAUSER_ROLE.
     * @param status True to enable transfers, false to disable.
     */
    function setTransfersEnabled(bool status) public onlyRole(PAUSER_ROLE) {
        require(transfersEnabled != status, "HoloToken: status not changed");
        transfersEnabled = status;
        emit TransfersEnabledChanged(status);
    }

    /**
     * @dev Adds or removes an address from the transfer whitelist. Only callable by PAUSER_ROLE.
     * @param addr The address to update.
     * @param status True to add to the whitelist, false to remove.
     */
    function updateTransferWhitelist(
        address addr,
        bool status
    ) public onlyRole(PAUSER_ROLE) {
        require(
            addr != address(0),
            "HoloToken: Whitelist address is the zero address"
        );
        transferWhitelist[addr] = status;
        emit AddressWhitelistChanged(addr, status);
    }

    // --- Public Functions ---

    /**
     * @dev Creates new tokens and assigns them to an address.
     * Can only be called by a minter.
     * @param to The address that will receive the minted tokens.
     * @param amount The amount of tokens to mint.
     */
    function mint(address to, uint256 amount) public onlyRole(MINTER_ROLE) {
        require(
            totalSupply() + amount <= MAX_SUPPLY,
            "HoloToken: Max supply exceeded"
        );
        _mint(to, amount);
        emit TokensMinted(_msgSender(), to, amount);
    }

    // --- Internal Hooks ---

    /**
     * @dev Overrides the _update hook to enforce transfer rules.
     */
    function _update(
        address from,
        address to,
        uint256 amount
    ) internal override {
        // Only apply restrictions to regular transfers, not minting (from == address(0)).
        if (from != address(0) && !transfersEnabled) {
            // Restricted mode: check for exemption.
            bool isExempt = transferWhitelist[from] || transferWhitelist[to];
            require(isExempt, "HoloToken: paused and not whitelisted");
        }
        // Call the parent _update function to execute the transfer.
        super._update(from, to, amount);
    }
}
