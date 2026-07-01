// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IPancakeFactory} from "./interfaces/IPancakeFactory.sol";

/// @title Drag - Dragon ecosystem ERC20 token with two-sided DEX tax.
/// @notice Fixed supply 21,000,000. 2.5% tax on EACH direction of a DEX trade
///         against the registered pair (buy and sell are taxed independently;
///         a full round-trip incurs 5% total).
/// @dev Tax accumulates inside the contract and is split by `distribute()`:
///      0.5% burn, 0.5% promoter pool, 0.5% community pool, 1% NFT dividend pool.
///      Distribution is auto-triggered at the end of any `_update` once
///      `accumulatedTax >= DISTRIBUTE_THRESHOLD`; `distribute()` remains
///      callable as a permissionless fallback.
///      The Drag/WBNB pair is created (or adopted, if already present) inside
///      the constructor and stored as `immutable`. There is no setter — the
///      DEX pair binding is fixed at deployment with no owner override.
contract Drag is ERC20, Ownable {
    uint256 public constant MAX_SUPPLY = 21_000_000 ether;
    /// @notice Genesis pre-mine: the non-mining allocation. Emission (the
    ///         remaining 19.95M, == Mining.REWARDS_CAP) is minted on demand by
    ///         the Mining contract, so INITIAL_SUPPLY + REWARDS_CAP == MAX_SUPPLY.
    uint256 public constant INITIAL_SUPPLY = 1_050_000 ether;

    uint256 public constant TAX_BPS = 250;
    uint256 public constant BURN_BPS = 50;
    uint256 public constant PROMOTER_BPS = 50;
    uint256 public constant COMMUNITY_BPS = 50;
    uint256 public constant NFT_DIVIDEND_BPS = 100;
    uint256 public constant BPS_DENOMINATOR = 10_000;
    address public constant DEAD = 0x000000000000000000000000000000000000dEaD;

    uint256 public constant DISTRIBUTE_THRESHOLD = 100 ether;

    /// @notice The PancakeSwap V2 Drag/WBNB pair. Created in the constructor;
    ///         immutable and not owner-overridable.
    address public immutable dexPair;

    address public promoterPool;
    address public communityPool;
    address public nftDividendPool;

    bool public recipientsLocked;

    /// @notice The sole address allowed to mint (the Mining contract). Owner
    ///         can re-set it until ownership is renounced, after which it is
    ///         frozen permanently. Mining is wired in a later deploy phase, so
    ///         this must stay changeable after the core token/NFT launch.
    address public minter;

    uint256 public accumulatedTax;

    mapping(address => bool) public isExempt;

    /// @dev Reentrancy flag for the auto-distribute path inside `_update`.
    ///      Set while `_distribute` is executing so its internal `_transfer`
    ///      calls (which recurse into `_update`) skip the auto-trigger check.
    bool private _distributing;

    event DexPairSet(address indexed pair);
    event RecipientsSet(address promoter, address community, address nftDividend);
    event MinterSet(address indexed minter);
    event ExemptUpdated(address indexed account, bool exempt);
    event TaxCollected(address indexed seller, uint256 amount);
    event Distributed(uint256 burnAmount, uint256 promoterAmount, uint256 communityAmount, uint256 nftAmount);

    error RecipientsAlreadyLocked();
    error ZeroAddress();
    error BelowThreshold(uint256 accumulated, uint256 threshold);
    error RecipientsNotSet();
    error NotMinter();
    error ZeroAmount();
    error MaxSupplyExceeded();

    /// @param factory PancakeSwap V2 factory address (mainnet:
    ///        0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73).
    /// @param wbnb    WBNB token address (mainnet:
    ///        0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c).
    constructor(address factory, address wbnb) ERC20("Dragon", "DRAG") Ownable(msg.sender) {
        if (factory == address(0) || wbnb == address(0)) revert ZeroAddress();

        _mint(msg.sender, INITIAL_SUPPLY);
        isExempt[msg.sender] = true;
        isExempt[address(this)] = true;

        // Adopt an existing pair if the factory already has one (e.g. a
        // re-deploy on a fork), otherwise create a fresh empty pair. Either
        // way the binding is locked into bytecode at construction.
        IPancakeFactory f = IPancakeFactory(factory);
        address existing = f.getPair(address(this), wbnb);
        address pair = existing != address(0) ? existing : f.createPair(address(this), wbnb);
        dexPair = pair;
        emit DexPairSet(pair);
    }

    /// @notice Bind the three downstream recipient pools. Locks itself after success.
    function setRecipients(address promoter, address community, address nftDividend) external onlyOwner {
        if (recipientsLocked) revert RecipientsAlreadyLocked();
        if (promoter == address(0) || community == address(0) || nftDividend == address(0)) revert ZeroAddress();

        promoterPool = promoter;
        communityPool = community;
        nftDividendPool = nftDividend;
        recipientsLocked = true;

        isExempt[promoter] = true;
        isExempt[community] = true;
        isExempt[nftDividend] = true;

        emit RecipientsSet(promoter, community, nftDividend);
    }

    /// @notice Bind the sole minter (the Mining contract). Owner-only and
    ///         re-settable until ownership is renounced, after which the minter
    ///         is frozen. Re-settable so the minter can be wired in a later
    ///         phase (and corrected) after the core token/NFT launch.
    function setMinter(address minter_) external onlyOwner {
        if (minter_ == address(0)) revert ZeroAddress();
        minter = minter_;
        emit MinterSet(minter_);
    }

    /// @notice Mint emission rewards. Restricted to `minter`; hard-capped at
    ///         MAX_SUPPLY. Mint is untaxed (`_update` taxes only `from != 0`).
    function mint(address to, uint256 amount) external {
        if (msg.sender != minter) revert NotMinter();
        if (amount == 0) revert ZeroAmount();
        if (totalSupply() + amount > MAX_SUPPLY) revert MaxSupplyExceeded();
        _mint(to, amount);
    }

    /// @notice Toggle tax exemption for an account. Intended for internal contracts (mining/vesting/etc).
    function setExempt(address account, bool exempt) external onlyOwner {
        if (account == address(0)) revert ZeroAddress();
        isExempt[account] = exempt;
        emit ExemptUpdated(account, exempt);
    }

    /// @notice Permissionless tax dispatcher. Manual fallback for the auto path.
    /// @dev Same threshold gate as the auto-trigger in `_update`. Useful when
    ///      tax accumulates without further sells (e.g. dust + idle period)
    ///      or when a caller wants to settle gas separately from a swap.
    function distribute() external {
        if (!recipientsLocked) revert RecipientsNotSet();
        if (accumulatedTax < DISTRIBUTE_THRESHOLD) revert BelowThreshold(accumulatedTax, DISTRIBUTE_THRESHOLD);
        _distribute();
    }

    function _distribute() internal {
        uint256 total = accumulatedTax;

        // NOTE: divisor is TAX_BPS (250), NOT BPS_DENOMINATOR (10_000),
        // because `total` is the already-collected 2.5% tax pool. e.g.
        // burn share = total * (BURN_BPS / TAX_BPS) = total * (50 / 250)
        //            = 20% of total = 0.5% of original trade volume.
        // Maintainers: do NOT change this denominator without re-deriving
        // the slice ratios — it would silently shrink each share to 1/40.
        uint256 burnAmount = (total * BURN_BPS) / TAX_BPS;
        uint256 promoterAmount = (total * PROMOTER_BPS) / TAX_BPS;
        uint256 communityAmount = (total * COMMUNITY_BPS) / TAX_BPS;
        uint256 nftAmount = total - burnAmount - promoterAmount - communityAmount;

        accumulatedTax = 0;
        _distributing = true;

        _transfer(address(this), DEAD, burnAmount);
        _transfer(address(this), promoterPool, promoterAmount);
        _transfer(address(this), communityPool, communityAmount);
        _transfer(address(this), nftDividendPool, nftAmount);

        _distributing = false;

        emit Distributed(burnAmount, promoterAmount, communityAmount, nftAmount);
    }

    function _update(address from, address to, uint256 value) internal override {
        // Two-sided DEX tax. A swap routes value through `dexPair`, so:
        //   - `to == dexPair`  → sell-side leg (user → pair), tax the sender
        //   - `from == dexPair` → buy-side leg (pair → user), tax the receiver
        // Either side is exempted via `isExempt[from]` or `isExempt[to]`
        // respectively so the pair itself and the LP-add path (router pulling
        // from an exempt account) stay clean. Mint (from == 0) and burn
        // (to == 0) are never taxed — the `from != 0` guard on isBuy is also
        // load-bearing during construction: `_mint` runs before `dexPair` is
        // assigned, so without it the constructor mint would match
        // `from == dexPair == address(0)` and tax the genesis supply.
        bool isSell = to == dexPair && from != address(0) && !isExempt[from];
        bool isBuy = from == dexPair && from != address(0) && to != address(0) && !isExempt[to];
        if (isSell || isBuy) {
            uint256 tax = (value * TAX_BPS) / BPS_DENOMINATOR;
            uint256 net = value - tax;

            super._update(from, address(this), tax);
            accumulatedTax += tax;
            emit TaxCollected(isSell ? from : to, tax);

            super._update(from, to, net);
        } else {
            super._update(from, to, value);
        }

        // Auto-distribute at the tail of any user-facing transfer. The
        // `_distributing` flag short-circuits the four internal _transfer
        // calls inside `_distribute` itself (they each re-enter `_update`).
        // The `recipientsLocked` gate keeps pre-wiring transfers (e.g. the
        // constructor mint, owner-funded seeding before setRecipients) safe.
        if (
            !_distributing &&
            recipientsLocked &&
            accumulatedTax >= DISTRIBUTE_THRESHOLD
        ) {
            _distribute();
        }
    }
}
