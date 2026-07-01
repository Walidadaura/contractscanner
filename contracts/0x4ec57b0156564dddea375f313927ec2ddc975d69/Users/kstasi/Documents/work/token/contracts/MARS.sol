pragma solidity ^0.6.0;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20Burnable.sol";
import "@openzeppelin/contracts/access/AccessControl.sol";

contract MARS is ERC20Burnable, AccessControl {
    mapping(address => bool) public blacklisted;

    /**
     * @dev Grants `DEFAULT_ADMIN_ROLE` to the
     * account that deploys the contract.
     *
     * See {ERC20-constructor}.
     */
    constructor(address _admin, uint256 initialSupply)
        public
        ERC20("MARS", "MARS")
        AccessControl()
    {
        _setupRole(DEFAULT_ADMIN_ROLE, _admin);
        _mint(_admin, initialSupply * 10**18);
    }

    /**
     * @dev Set the DEFAULT_ADMIN_ROLE to `_newAdmin`.
     *
     * Requirements:
     *
     * - the caller must have the `DEFAULT_ADMIN_ROLE`.
     */
    function changeAdmin(address _newAdmin) public {
        require(
            hasRole(DEFAULT_ADMIN_ROLE, _msgSender()),
            "changeAdmin: bad role"
        );
        _setupRole(DEFAULT_ADMIN_ROLE, _newAdmin);
        renounceRole(DEFAULT_ADMIN_ROLE, _msgSender());
    }

    /**
     * @dev Creates `_amount` new tokens for `_to`.
     *
     * See {ERC20-_mint}.
     *
     * Requirements:
     *
     * - the caller must have the `DEFAULT_ADMIN_ROLE`.
     */
    function mint(address _to, uint256 _amount) public {
        require(hasRole(DEFAULT_ADMIN_ROLE, _msgSender()), "mint: bad role");
        _mint(_to, _amount);
    }

    /**
     * @dev Doesn't allow any transactions from/to the `_owner`.
     *
     * Requirements:
     *
     * - the caller must have the `DEFAULT_ADMIN_ROLE`.
     */
    function addToBlacklist(address _owner) public {
        require(
            hasRole(DEFAULT_ADMIN_ROLE, _msgSender()),
            "addToBlacklist: bad role"
        );
        blacklisted[_owner] = true;
    }

    /**
     * @dev Doesn't allow any transactions from/to the `owner`.
     *
     * Requirements:
     *
     * - the caller must have the `DEFAULT_ADMIN_ROLE`.
     */
    function removeFromBlacklist(address _owner) public {
        require(
            hasRole(DEFAULT_ADMIN_ROLE, _msgSender()),
            "removeFromBlacklist: bad role"
        );
        blacklisted[_owner] = false;
    }

    /**
     * @dev Hook that is called before any transfer of tokens. This includes
     * minting and burning.
     *
     * Calling conditions:
     *
     * - when `from` and `to` are both non-zero, `amount` of ``from``'s tokens
     * will be to transferred to `to`.
     * - when `from` is zero, `amount` tokens will be minted for `to`.
     * - when `to` is zero, `amount` of ``from``'s tokens will be burned.
     * - `from` and `to` are never both zero.
     *
     * To learn more about hooks, head to xref:ROOT:extending-contracts.adoc#using-hooks[Using Hooks].
     */
    function _beforeTokenTransfer(
        address _from,
        address _to,
        uint256
    ) internal override {
        require(
            !blacklisted[_from] && !blacklisted[_to],
            "_beforeTokenTransfer: blacklisted"
        );
    }
}
