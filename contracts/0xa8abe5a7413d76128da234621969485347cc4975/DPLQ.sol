// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title Deep Liquidity
 * @dev Deflationary token with a 1% burn fee on each transaction.
 */
contract DeepLiquidity {
    // --- Basic Settings ---
    string public name = "Deep Liquidity";
    string public symbol = "DPLQ";
    uint8 public constant decimals = 18;
    uint256 public totalSupply;

    // --- State Variables ---
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public isExcludedFromFee;

    address public owner;

    // --- Events ---
    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    /**
     * @dev Sets the total supply and assigns all tokens to the contract deployer.
     */
    constructor() {
        owner = msg.sender;
        
        // Minting 1,000,000 tokens with 18 decimals
        uint256 initialSupply = 1000000 * 10**18;
        totalSupply = initialSupply;
        balanceOf[msg.sender] = initialSupply;

        // Owner is excluded from fees by default (for distribution and liquidity)
        isExcludedFromFee[msg.sender] = true;

        emit Transfer(address(0), msg.sender, initialSupply);
    }

    /**
     * @dev Standard ERC20 transfer function.
     */
    function transfer(address to, uint256 amount) public returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    /**
     * @dev Standard ERC20 approve function to allow another address to spend tokens.
     */
    function approve(address spender, uint256 amount) public returns (bool) {
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    /**
     * @dev Standard ERC20 transferFrom function for delegated transfers.
     */
    function transferFrom(address from, address to, uint256 amount) public returns (bool) {
        require(allowance[from][msg.sender] >= amount, "ERC20: allowance exceeded");
        unchecked {
            allowance[from][msg.sender] -= amount;
        }
        _transfer(from, to, amount);
        return true;
    }

    /**
     * @dev Internal transfer function containing the deflationary tax logic.
     */
    function _transfer(address from, address to, uint256 amount) internal {
        require(from != address(0), "ERC20: transfer from zero address");
        require(to != address(0), "ERC20: transfer to zero address");
        
        uint256 fromBalance = balanceOf[from];
        require(fromBalance >= amount, "ERC20: insufficient balance");

        // Single debit from the sender's balance
        unchecked {
            balanceOf[from] = fromBalance - amount;
        }

        // Check if either sender or recipient is exempt from fees
        if (isExcludedFromFee[from] || isExcludedFromFee[to]) {
            unchecked {
                balanceOf[to] += amount;
            }
            emit Transfer(from, to, amount);
        } else {
            // BURN TAX LOGIC: 1% (100 basis points)
            uint256 burnAmt = (amount * 100) / 10000; 
            uint256 finalAmt = amount - burnAmt;

            // Reduce total supply (Burning tokens)
            if (burnAmt > 0) {
                unchecked {
                    totalSupply -= burnAmt;
                }
                // Emitting a transfer to the zero address as a burn record
                emit Transfer(from, address(0), burnAmt);
            }
            
            // Crediting the recipient with the remaining tokens
            unchecked {
                balanceOf[to] += finalAmt;
            }
            emit Transfer(from, to, finalAmt);
        }
    }
    
    /**
     * @dev Allows the owner to exclude or include addresses in the fee logic.
     * Useful for exchanges, pools, and initial token distribution.
     */
    function setExcludeFromFee(address account, bool status) external {
        require(msg.sender == owner, "DeepLiquidity: only owner can call this");
        isExcludedFromFee[account] = status;
    }
}