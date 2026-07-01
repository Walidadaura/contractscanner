// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract WHY is Ownable, ERC20 {
    
    uint256 public constant _totalSupply = 420_000_000_000_000 ether;
    uint256 public constant presaleAmount = 210_000_000_000_000 ether;
    uint256 public hardCap;
    uint256 public endBlockNumber;
    bool public saleOpen;
    bool public claimOpen;
    bool public refundOpen;
    uint256 public totalDeposit;

    mapping(address => uint256) public deposit;
    mapping(address => uint256) public position;
    mapping(address => bool) public claimed;

    event SaleOpen(uint256 blockNumber);
    event SaleClose(uint256 blockNumber);
    event ClaimOpen(uint256 blockNumber);
    event RefundOpen(uint256 blockNumber);
    event Hug(address indexed from, uint256 indexed value, uint256 indexed total);
    event Claim(address to, uint256 amount);
    event Refund(address to, uint256 amount);

    constructor() ERC20("why", "WHY") Ownable(_msgSender()) {
        _mint(_msgSender(), _totalSupply - presaleAmount);
    }

    function hug() public payable {
        require(saleOpen, "Sale not open");
        require(deposit[_msgSender()] == 0, "Once per wallet");
        uint256 amt = msg.value;
        require(amt >= 0.1 ether && amt <= 5 ether, "Invalid deposit");
        deposit[_msgSender()] = amt;
        totalDeposit += amt;
        position[_msgSender()] = block.number;
        emit Hug(_msgSender(), amt, totalDeposit);
    }

    function claim() public {
        require(claimOpen, "Claim not open");
        require(!claimed[_msgSender()], "Claimed");
        require(position[_msgSender()] <= endBlockNumber, "Invalid position");
        claimed[_msgSender()] = true;
        uint256 amt = (deposit[msg.sender] * presaleAmount) / hardCap;
        require(amt > 0, "No token to claim");
        _mint(_msgSender(), amt);
        emit Claim(_msgSender(), amt);
    }

    function refund() public {
        require(refundOpen, "Refund not open");
        require(position[_msgSender()] > endBlockNumber, "Only fund exceed hardcap can be refund");
        uint256 fund = deposit[_msgSender()];
        require(fund > 0, "No fund");
        deposit[_msgSender()] = 0;
        (bool success, ) = _msgSender().call{value: fund}("");
        require(success, "ETH transfer failed.");
        emit Refund(_msgSender(), fund);
    }

    function openSale() public onlyOwner {
        saleOpen = true;
        emit SaleOpen(block.number);
    }

    function closeSale() public onlyOwner {
        saleOpen = false;
        emit SaleClose(block.number);
    }

    function setHardcapAndEndblock(uint256 _cap, uint256 _block) public onlyOwner {
        hardCap = _cap;
        endBlockNumber = _block;
    }

    function openClaim() public onlyOwner {
        claimOpen = true;
        emit ClaimOpen(block.number);
    }

    function openRefund() public onlyOwner {
        refundOpen = true;
        emit RefundOpen(block.number);
    }

    function collectFund(uint256 _balance) public onlyOwner {
        require(_balance > 0, "No ETH to withdraw");
        (bool success, ) = _msgSender().call{value: _balance}("");
        require(success, "ETH transfer failed.");
    }

    receive() external payable {}
}
