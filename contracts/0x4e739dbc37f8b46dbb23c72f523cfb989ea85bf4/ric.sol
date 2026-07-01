// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract RichCoin is ERC20, Ownable {
    uint256 public constant TAX_DENOMINATOR = 10_000;

    uint256 public constant INLATIO1_TAX = 200; // 2%
    uint256 public constant INLATIO2_TAX = 50;  // 0.5%
    uint256 public constant TOTAL_TAX = 250;    // 2.5%

    address public immutable inlatio1;
    address public immutable inlatio2;
    address public pair;

    mapping(address => bool) public isExcludedFromTax;
    mapping(address => bool) public automatedMarketMakerPairs;

    struct AllocationWallets {
        address ecosystem;
        address liquidity;
        address superAppReserve;
        address publicSale;
        address development;
        address marketing;
        address referralRewards;
        address teamAdvisors;
        address burnReserve;
        address stakingRewards;
    }

    struct Inlatio {
        address inlatio1;
        address inlatio2;
    }

    constructor(
        AllocationWallets memory wallets,
        Inlatio memory inlatio
    ) ERC20("RichCoin", "RIC") Ownable(msg.sender) {
        require(inlatio.inlatio1 != address(0), "Invalid inlatio1");
        require(inlatio.inlatio2 != address(0), "Invalid inlatio2");

        inlatio1 = inlatio.inlatio1;
        inlatio2 = inlatio.inlatio2;

        _mint(wallets.ecosystem, 2_000_000_000 * 10 ** decimals());
        _mint(wallets.liquidity, 1_500_000_000 * 10 ** decimals());
        _mint(wallets.superAppReserve, 1_000_000_000 * 10 ** decimals());
        _mint(wallets.publicSale, 1_000_000_000 * 10 ** decimals());
        _mint(wallets.development, 1_000_000_000 * 10 ** decimals());
        _mint(wallets.marketing, 500_000_000 * 10 ** decimals());
        _mint(wallets.referralRewards, 500_000_000 * 10 ** decimals());
        _mint(wallets.teamAdvisors, 500_000_000 * 10 ** decimals());
        _mint(wallets.burnReserve, 1_000_000_000 * 10 ** decimals());
        _mint(wallets.stakingRewards, 1_000_000_000 * 10 ** decimals());

        isExcludedFromTax[msg.sender] = true;
        isExcludedFromTax[address(this)] = true;
        isExcludedFromTax[inlatio1] = true;
        isExcludedFromTax[inlatio2] = true;
    }

    function setPair(address _pair) external onlyOwner {
        require(_pair != address(0), "Invalid pair");
        pair = _pair;
        automatedMarketMakerPairs[_pair] = true;
    }

    function _update(address from, address to, uint256 amount) internal override {
        if (
            amount == 0 ||
            isExcludedFromTax[from] ||
            isExcludedFromTax[to]
        ) {
            super._update(from, to, amount);
            return;
        }

        bool isBuy = automatedMarketMakerPairs[from];
        bool isSell = automatedMarketMakerPairs[to];

        if (isBuy || isSell) {
            uint256 inlatio1Amount = (amount * INLATIO1_TAX) / TAX_DENOMINATOR;
            uint256 inlatio2Amount = (amount * INLATIO2_TAX) / TAX_DENOMINATOR;
            uint256 transferAmount = amount - inlatio1Amount - inlatio2Amount;

            super._update(from, inlatio1, inlatio1Amount);
            super._update(from, inlatio2, inlatio2Amount);
            super._update(from, to, transferAmount);
        } else {
            super._update(from, to, amount);
        }
    }
}