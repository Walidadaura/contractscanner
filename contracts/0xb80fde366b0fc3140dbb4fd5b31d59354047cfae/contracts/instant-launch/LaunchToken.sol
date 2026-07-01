// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC20} from "solady/src/tokens/ERC20.sol";

/// @title LaunchToken
/// @notice Gas-optimized ERC20 with 5-phase anti-sniper protection, optional SERV holder
/// window, and a linearly-decaying buy-side burn tax.
/// Master contract for ERC-1167 clones deployed via TokenFactory.
///
/// Anti-sniper phases (starts when enableTrading is called):
///   Phase 1 (0–300s):    maxTx = 2M  (0.2%),  maxWallet = 4M  (0.4%)
///   Phase 2 (300–600s):  maxTx = 5M  (0.5%),  maxWallet = 8M  (0.8%)
///   Phase 3 (600–900s):  maxTx = 5M  (0.5%),  maxWallet = 10M (1.0%)
///   Phase 4 (900–1200s): maxTx = 5M  (0.5%),  maxWallet = 20M (2.0%)
///   Phase 5 (1200s+):    maxTx = 20M (2.0%),  maxWallet = unlimited
///
/// Decay burn (active during the decay window set at enableTrading):
///   burnPct = 99 × (decayEnd − block.timestamp) / decayDuration
///   Applied only when the Aerodrome pool sends tokens to a buyer (pool → user).
///   Sells (user → pool) are never burned.
///   After decayEnd the burn is permanently zero.
///
/// SERV window (optional, set via enableTrading servWindowSeconds > 0):
///   Only addresses in servWhitelisted can receive tokens until servWindowEnd.
///   Sells to pool are always allowed. Exempt addresses bypass this check.
contract LaunchToken is ERC20 {
    uint256 public constant TOTAL_SUPPLY = 1_000_000_000 * 10 ** 18;

    // Phase boundaries (seconds elapsed since launchTime)
    uint256 internal constant PHASE1_END = 300;    // 5 min
    uint256 internal constant PHASE2_END = 600;    // 10 min
    uint256 internal constant PHASE3_END = 900;    // 15 min
    uint256 internal constant PHASE4_END = 1200;   // 20 min

    // Per-transaction caps
    uint256 internal constant PHASE1_MAX_TX     =  2_000_000 * 1e18;  // 0.2%
    uint256 internal constant PHASE2_MAX_TX     =  5_000_000 * 1e18;  // 0.5%
    uint256 internal constant PHASE3_MAX_TX     =  5_000_000 * 1e18;  // 0.5%
    uint256 internal constant PHASE4_MAX_TX     =  5_000_000 * 1e18;  // 0.5%
    uint256 internal constant PHASE5_MAX_TX     = 20_000_000 * 1e18;  // 2.0% - permanent

    // Cumulative wallet caps
    uint256 internal constant PHASE1_MAX_WALLET =  4_000_000 * 1e18;  // 0.4%
    uint256 internal constant PHASE2_MAX_WALLET =  8_000_000 * 1e18;  // 0.8%
    uint256 internal constant PHASE3_MAX_WALLET = 10_000_000 * 1e18;  // 1.0%
    uint256 internal constant PHASE4_MAX_WALLET = 20_000_000 * 1e18;  // 2.0%
    // Phase 5 has no wallet cap

    // Decay burn: starting tax percentage (99 = 99%)
    uint256 internal constant DECAY_START_TAX = 99;

    string private _name;
    string private _symbol;
    bool private _initialized;

    address public deployer;
    address public pool;
    uint256 public launchTime;
    mapping(address => bool) public isExempt;

    uint256 public servWindowEnd;
    mapping(address => bool) public servWhitelisted;

    // Decay burn state - both zero means no decay configured
    uint256 public decayEnd;
    uint256 public decayDuration;

    // Phase cap state - false by default; set once at enableTrading
    bool public phaseCapsEnabled;

    error AlreadyInitialized();
    error ZeroAddress();
    error NotDeployer();
    error TradingNotEnabled();
    error TradingAlreadyEnabled();
    error ExceedsMaxTx();
    error ExceedsMaxWallet();
    error NotSERVWhitelisted();

    event TokenInitialized(string name, string symbol, address indexed recipient, address indexed deployer);
    event TradingEnabled(address indexed pool, uint256 launchTime);
    event ExemptStatusChanged(address indexed account, bool exempt);
    event ServWindowSet(uint256 windowEnd);
    event ServWhitelistAdded(uint256 count);
    event DecayEnabled(uint256 decayEnd, uint256 decayDuration);
    event TokensBurned(address indexed from, uint256 amount);
    event PhaseCapsEnabled();

    /// @notice Lock the implementation contract to prevent initialization.
    /// Clones are unaffected - they have their own storage.
    constructor() {
        _initialized = true;
    }

    modifier onlyDeployer() {
        if (msg.sender != deployer) revert NotDeployer();
        _;
    }

    /// @notice Initialize the clone with name, symbol, mint supply to recipient,
    /// and set the deployer (anti-sniper admin).
    function initialize(
        string calldata tokenName,
        string calldata tokenSymbol,
        address recipient,
        address deployer_
    ) external {
        if (_initialized) revert AlreadyInitialized();
        if (recipient == address(0)) revert ZeroAddress();
        if (deployer_ == address(0)) revert ZeroAddress();

        _initialized = true;
        _name = tokenName;
        _symbol = tokenSymbol;
        deployer = deployer_;
        isExempt[deployer_] = true;

        _mint(recipient, TOTAL_SUPPLY);

        emit TokenInitialized(tokenName, tokenSymbol, recipient, deployer_);
    }

    /// @notice Enable trading, start the anti-sniper countdown, and optionally
    /// start the decay burn window and/or phase caps.
    /// @param pool_ The Aerodrome pool address (used for buy/sell detection).
    /// @param servWindowSeconds SERV holder window duration in seconds. 0 = disabled.
    /// @param decayDuration_ Decay burn window in seconds. 0 = no decay burn.
    /// @param phaseCapsEnabled_ Enable per-phase maxTx/maxWallet caps. False by default.
    function enableTrading(
        address pool_,
        uint256 servWindowSeconds,
        uint256 decayDuration_,
        bool phaseCapsEnabled_
    ) external onlyDeployer {
        if (launchTime != 0) revert TradingAlreadyEnabled();
        if (pool_ == address(0)) revert ZeroAddress();

        pool = pool_;
        launchTime = block.timestamp;

        if (servWindowSeconds > 0) {
            servWindowEnd = block.timestamp + servWindowSeconds;
            emit ServWindowSet(servWindowEnd);
        }

        if (decayDuration_ > 0) {
            decayDuration = decayDuration_;
            decayEnd = block.timestamp + decayDuration_;
            emit DecayEnabled(decayEnd, decayDuration_);
        }

        if (phaseCapsEnabled_) {
            phaseCapsEnabled = true;
            emit PhaseCapsEnabled();
        }

        emit TradingEnabled(pool_, block.timestamp);
    }

    /// @notice Mark an address as exempt from anti-sniper limits.
    function setExempt(address account, bool exempt) external onlyDeployer {
        isExempt[account] = exempt;
        emit ExemptStatusChanged(account, exempt);
    }

    /// @notice Add addresses to the SERV holder whitelist.
    /// Only whitelisted addresses can receive tokens while servWindowEnd is active.
    /// @param accounts Addresses to whitelist.
    function addToServWhitelist(address[] calldata accounts) external onlyDeployer {
        for (uint256 i = 0; i < accounts.length; i++) {
            servWhitelisted[accounts[i]] = true;
        }
        emit ServWhitelistAdded(accounts.length);
    }

    /// @notice Current burn percentage (0–99). Zero outside the decay window.
    function currentBurnPct() external view returns (uint256) {
        if (decayEnd == 0 || block.timestamp >= decayEnd) return 0;
        return (DECAY_START_TAX * (decayEnd - block.timestamp)) / decayDuration;
    }

    function name() public view override returns (string memory) {
        return _name;
    }

    function symbol() public view override returns (string memory) {
        return _symbol;
    }

    /// @dev Intercepts pool→user transfers during the decay window.
    /// Burns burnPct of the transferred amount from the pool; forwards the rest to the user.
    /// The pool's total balance decreases by the full `amount` either way.
    /// Applies to both transfer() and transferFrom() so approved-spender paths cannot bypass the burn.
    function transfer(address to, uint256 amount) public override returns (bool) {
        if (
            decayEnd != 0 &&
            block.timestamp < decayEnd &&
            msg.sender == pool &&
            !isExempt[to]
        ) {
            uint256 timeRemaining = decayEnd - block.timestamp;
            uint256 burnPct = (DECAY_START_TAX * timeRemaining) / decayDuration;
            if (burnPct > 0) {
                uint256 burnAmount = (amount * burnPct) / 100;
                uint256 userAmount = amount - burnAmount;
                // Transfer reduced amount to user - triggers _beforeTokenTransfer
                // with userAmount so phase caps are checked against what user actually receives.
                super.transfer(to, userAmount);
                // Burn remainder from pool. _beforeTokenTransfer skips checks when to==address(0).
                _burn(msg.sender, burnAmount);
                emit TokensBurned(msg.sender, burnAmount);
                return true;
            }
        }
        return super.transfer(to, amount);
    }

    /// @dev Same burn interception as transfer(), but for the transferFrom() path.
    /// The allowance is consumed for the full `amount` so that burnAmount cannot be re-spent.
    function transferFrom(address from, address to, uint256 amount) public override returns (bool) {
        if (
            decayEnd != 0 &&
            block.timestamp < decayEnd &&
            from == pool &&
            !isExempt[to]
        ) {
            uint256 timeRemaining = decayEnd - block.timestamp;
            uint256 burnPct = (DECAY_START_TAX * timeRemaining) / decayDuration;
            if (burnPct > 0) {
                uint256 burnAmount = (amount * burnPct) / 100;
                uint256 userAmount = amount - burnAmount;
                // Spend the full allowance for `amount` - not just userAmount.
                // Leaving burnAmount unspent would allow the caller to double-spend it.
                _spendAllowance(from, msg.sender, amount);
                // Transfer reduced amount to recipient - triggers _beforeTokenTransfer
                // with userAmount so phase caps are checked against what user receives.
                _transfer(from, to, userAmount);
                // Burn remainder from pool. _beforeTokenTransfer skips checks when to==address(0).
                _burn(from, burnAmount);
                emit TokensBurned(from, burnAmount);
                return true;
            }
        }
        return super.transferFrom(from, to, amount);
    }

    /// @dev Anti-sniper enforcement hook. Runs on every transfer including mint/burn.
    function _beforeTokenTransfer(address from, address to, uint256 amount) internal override {
        // Minting (from == address(0)) is always allowed - only happens in initialize.
        if (from == address(0)) return;

        // Burning (to == address(0)) is always allowed - includes internal decay burns.
        if (to == address(0)) return;

        // Before enableTrading: only transfers FROM exempt addresses are permitted.
        // Checking this before the broad isExempt bypass ensures the Aerodrome pool
        // (non-exempt) cannot route tokens through an exempt address like the NFP
        // Manager and use its sweepToken path to extract tokens pre-launch - even if
        // that exempt address is temporarily in the exempt set for LP minting.
        if (launchTime == 0 && !isExempt[from]) revert TradingNotEnabled();

        // Exempt addresses bypass all post-launch checks.
        if (isExempt[from] || isExempt[to]) return;

        // SERV holder window: only whitelisted addresses can receive tokens.
        // Sells (to == pool) are always allowed. Exempt addresses returned early above.
        if (servWindowEnd != 0 && block.timestamp < servWindowEnd && to != pool) {
            if (!servWhitelisted[to]) revert NotSERVWhitelisted();
        }

        // Phase caps are optional - skip entirely when disabled (default).
        if (!phaseCapsEnabled) return;

        uint256 elapsed = block.timestamp - launchTime;

        // Fast path: after 20 min the only limit is a permanent per-tx cap.
        // This is the steady-state for a token's entire lifetime post-launch.
        if (elapsed >= PHASE4_END) {
            if (amount > PHASE5_MAX_TX) revert ExceedsMaxTx();
            return;
        }

        if (elapsed < PHASE1_END) {
            if (amount > PHASE1_MAX_TX) revert ExceedsMaxTx();
            if (to != pool && balanceOf(to) + amount > PHASE1_MAX_WALLET) revert ExceedsMaxWallet();
        } else if (elapsed < PHASE2_END) {
            if (amount > PHASE2_MAX_TX) revert ExceedsMaxTx();
            if (to != pool && balanceOf(to) + amount > PHASE2_MAX_WALLET) revert ExceedsMaxWallet();
        } else if (elapsed < PHASE3_END) {
            if (amount > PHASE3_MAX_TX) revert ExceedsMaxTx();
            if (to != pool && balanceOf(to) + amount > PHASE3_MAX_WALLET) revert ExceedsMaxWallet();
        } else {
            // Phase 4: elapsed is in [PHASE3_END, PHASE4_END)
            if (amount > PHASE4_MAX_TX) revert ExceedsMaxTx();
            if (to != pool && balanceOf(to) + amount > PHASE4_MAX_WALLET) revert ExceedsMaxWallet();
        }
    }
}
