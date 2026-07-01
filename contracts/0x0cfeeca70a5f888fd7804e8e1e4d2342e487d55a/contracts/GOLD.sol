// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/metatx/ERC2771Context.sol";

/**
 * @title MintableToken
 * @dev 支持 EIP-2771 元交易的代币合约
 * 用户可以通过支付 USDT 来 mint 代币，gas 费由中继器代付
 * 
 * 功能特性：
 * - 1 USDT = 100,000 代币
 * - 总量上限：10亿代币
 * - 支持 Meta Transactions (EIP-2771)
 */
contract MintableToken is ERC20, Ownable, ERC2771Context {
    // USDT 代币地址 (BSC Mainnet: 0x55d398326f99059fF775485246999027B3197955)
    address public immutable USDT_ADDRESS;
    
    // 铸造比例: 1 USDT = 5,000 代币
    uint256 public constant MINT_RATIO = 5_000;
    
    // 总量上限: 10亿代币
    uint256 public constant MAX_SUPPLY = 1_000_000_000 * 10**18;
    
    // 预挖数量: 2.5亿代币（给dev）
    uint256 public constant PREMINE_AMOUNT = 250_000_000 * 10**18;
    
    // 散户mint上限: 7.5亿代币
    uint256 public constant PUBLIC_MINT_CAP = 750_000_000 * 10**18;
    
    // 已经被散户mint的数量
    uint256 public publicMinted;
    
    // USDT 精度是 18 位
    uint256 public constant USDT_DECIMALS = 18;
    
    // 收款地址
    address public treasury;
    
    // 是否暂停 mint
    bool public mintPaused;
    
    event Minted(address indexed user, uint256 usdtAmount, uint256 tokenAmount);
    event TreasuryUpdated(address indexed oldTreasury, address indexed newTreasury);
    event MintPausedUpdated(bool paused);
    
    /**
     * @dev 构造函数
     * @param _usdtAddress USDT 代币地址
     * @param _trustedForwarder 可信的中继器地址 (EIP-2771)
     * @param _treasury 收款地址
     */
    constructor(
        address _usdtAddress,
        address _trustedForwarder,
        address _treasury,
        address _devAddress
    ) 
        ERC20("Gold402", "GOLD") 
        Ownable(msg.sender)
        ERC2771Context(_trustedForwarder)
    {
        require(_usdtAddress != address(0), "Invalid USDT address");
        require(_treasury != address(0), "Invalid treasury address");
        require(_devAddress != address(0), "Invalid dev address");
        
        USDT_ADDRESS = _usdtAddress;
        treasury = _treasury;
        
        // 预挖 2.5 亿代币给 dev 地址
        _mint(_devAddress, PREMINE_AMOUNT);
    }
    
    /**
     * @dev 使用 1 USDT 铸造代币（固定数量）
     * 
     * 用户流程：
     * 1. 用户先授权 USDT 给本合约 (approve)
     * 2. 用户签名 mint 交易
     * 3. 中继器提交签名交易并支付 gas
     * 
     * 每次 mint 固定使用 1 USDT，获得 5,000 代币
     * 散户mint上限: 7.5亿代币
     */
    function mint() external {
        require(!mintPaused, "Minting is paused");
        
        // 固定 mint 数量: 1 USDT
        uint256 usdtAmount = 1 * 10**USDT_DECIMALS;
        
        // 计算可以铸造的代币数量: 5,000 代币
        uint256 tokenAmount = (usdtAmount * MINT_RATIO * 10**decimals()) / (10**USDT_DECIMALS);
        
        // 检查散户mint是否超过上限 (7.5亿)
        require(publicMinted + tokenAmount <= PUBLIC_MINT_CAP, "Exceeds public mint cap");
        
        // 检查是否超过总量上限 (10亿，包含预挖的2.5亿)
        require(totalSupply() + tokenAmount <= MAX_SUPPLY, "Exceeds max supply");
        
        // 获取真实的调用者 (支持 EIP-2771)
        address user = _msgSender();
        
        // 从用户转移 1 USDT 到 treasury
        IERC20 usdt = IERC20(USDT_ADDRESS);
        require(
            usdt.transferFrom(user, treasury, usdtAmount),
            "USDT transfer failed"
        );
        
        // 铸造 5,000 代币给用户
        _mint(user, tokenAmount);
        
        // 记录散户mint数量
        publicMinted += tokenAmount;
        
        emit Minted(user, usdtAmount, tokenAmount);
    }
    
    /**
     * @dev 设置收款地址
     */
    function setTreasury(address _treasury) external onlyOwner {
        require(_treasury != address(0), "Invalid treasury address");
        address oldTreasury = treasury;
        treasury = _treasury;
        emit TreasuryUpdated(oldTreasury, _treasury);
    }
    
    /**
     * @dev 暂停/恢复 mint
     */
    function setMintPaused(bool _paused) external onlyOwner {
        mintPaused = _paused;
        emit MintPausedUpdated(_paused);
    }
    
    /**
     * @dev 覆盖 _msgSender 以支持 EIP-2771
     */
    function _msgSender() internal view override(Context, ERC2771Context) returns (address) {
        return ERC2771Context._msgSender();
    }
    
    /**
     * @dev 覆盖 _msgData 以支持 EIP-2771
     */
    function _msgData() internal view override(Context, ERC2771Context) returns (bytes calldata) {
        return ERC2771Context._msgData();
    }
    
    /**
     * @dev 覆盖 _contextSuffixLength 以支持 EIP-2771
     */
    function _contextSuffixLength() internal view override(Context, ERC2771Context) returns (uint256) {
        return ERC2771Context._contextSuffixLength();
    }
}
