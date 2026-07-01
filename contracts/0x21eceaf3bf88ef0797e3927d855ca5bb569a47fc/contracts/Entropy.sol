// SPDX-License-Identifier: MIT
//  ______ _   _ _______ _____   ____  _______     __
// |  ____| \ | |__   __|  __ \ / __ \|  __ \ \   / /
// | |__  |  \| |  | |  | |__) | |  | | |__) \ \_/ / 
// |  __| | . ` |  | |  |  _  /| |  | |  ___/ \   /  
// | |____| |\  |  | |  | | \ \| |__| | |      | |   
// |______|_| \_|  |_|  |_|  \_\\____/|_|      |_|   
                                                   
                                                   
pragma solidity ^0.8.13;

import {IUniswapV3Pool} from "./@uniswap/v3-core/contracts/interfaces/IUniswapV3Pool.sol";
import {IUniswapV3Factory} from "./@uniswap/v3-core/contracts/interfaces/IUniswapV3Factory.sol";
import {INonfungiblePositionManager} from "./@uniswap/v3-periphery/contracts/interfaces/INonfungiblePositionManager.sol";
import {WETH} from "./solmate/tokens/WETH.sol";
import {ERC20} from "./solmate/tokens/ERC20.sol";
import {ERC721} from "./solmate/tokens/ERC721.sol";
import {Owned} from "./solmate/auth/Owned.sol";
import {TheVoid} from "./TheVoid.sol";
import {LiquidityLock} from "./LiquidityLock.sol";


contract Entropy is Owned {
  INonfungiblePositionManager public immutable uniswapV3PositionManager;
  IUniswapV3Pool public pool;
  TheVoid public void;
  LiquidityLock public lock;

  // base
  address public constant weth = 0x4200000000000000000000000000000000000006;
  // base
  address public constant positionManager = 0x03a520b32C04BF3bEEf7BEb72E919cf822Ed34f1;
  // base
  address public constant factoryAddress = 0x33128a8fC17869897dcE68Ed026d694621f6FDfD;


  uint24 private constant poolFee = 10_000;
  uint256 private tokenSupply = 100_000_000e18;
  uint256 private benchmarkSupply = tokenSupply / 100;
  address private deployer;
  address private token0;
     uint256 entropyCap = 0.1 ether;
     uint256 public entropyChecks = 6;
     uint256 public nextVoidTime;
     uint256 public timeLeft;




  /// @dev The minimum value that can be returned from #getSqrtRatioAtTick. Equivalent to getSqrtRatioAtTick(MIN_TICK)
  uint160 internal constant MIN_SQRT_RATIO = 4295128739;
  /// @dev The maximum value that can be returned from #getSqrtRatioAtTick. Equivalent to getSqrtRatioAtTick(MAX_TICK)
  uint160 internal constant MAX_SQRT_RATIO = 1461446703485210103287273052203988822378723970342;

  constructor() Owned(msg.sender) {
    deployer = msg.sender;
    void = new TheVoid(msg.sender, tokenSupply);
    lock = new LiquidityLock(msg.sender);

    ERC20(void).approve(address(positionManager), type(uint256).max);
    WETH(payable(weth)).approve(address(positionManager), type(uint256).max);

    void.renounceOwnership();
  }

  receive() external payable {
    WETH(payable(weth)).deposit{value: msg.value}();
  }

function timeLeftCheck() external returns (uint256) {
    timeLeft = nextVoidTime - block.timestamp;
    return timeLeft;
}

function claimFees() external {
    uint256 wethBalance = WETH(payable(weth)).balanceOf(address(this));
    lock.claimFees();
    uint256 wethBalanceAfter = WETH(payable(weth)).balanceOf(address(this));
    uint256 voidBalance = void.balanceOf(address(this));
    uint256 wethGain = (wethBalanceAfter - wethBalance);
    if (wethGain > 0 || voidBalance > 0) {
      WETH(payable(weth)).transfer(owner, wethGain);
            void.transfer(address(owner), voidBalance);
    }
    } 

  function claimVoid() external {
    uint256 VOID_INTERVAL = 12 hours;
    uint256 voidedSupply = void.balanceOf(address(0));
    uint256 totalEntropy = voidedSupply / benchmarkSupply;
    if (totalEntropy >= 5) {
      VOID_INTERVAL += 6 hours;
    }
    if (totalEntropy >= 10) {
      VOID_INTERVAL += 6 hours;
    }
    if (totalEntropy >= 15) {
      VOID_INTERVAL += 6 hours;
    }
    if (totalEntropy >= 30) {
      VOID_INTERVAL += 6 hours;
    }
    if (totalEntropy >= 50) {
      VOID_INTERVAL += 12 hours;
    }
     require(block.timestamp >= nextVoidTime, "Void interval has not passed yet");

    uint256 wethBalance = WETH(payable(weth)).balanceOf(address(this));
    lock.claimBurn();
    lock.claimFees();
    nextVoidTime = block.timestamp + VOID_INTERVAL;
    uint256 voidBalance = void.balanceOf(address(this));
    uint256 wethBalanceAfter = WETH(payable(weth)).balanceOf(address(this));
    uint256 wethGain = (wethBalanceAfter - wethBalance);
    if (wethGain > 0 || voidBalance > 0) {
      WETH(payable(weth)).transfer(owner, wethGain);
            void.transfer(address(0), voidBalance);
    }
  }
  function setEntropyChecks(uint256 _newCheckCount) external onlyOwner {
    entropyChecks = _newCheckCount;
  }
   function setEntropyCap(uint256 _newEntropyCap) external onlyOwner {
    entropyCap = _newEntropyCap;
  }
  function causeChaos() external {
    if (lock.nftId() == 0) {
      return;
    } else if (address(pool) == address(0)) {
      IUniswapV3Factory factory = IUniswapV3Factory(factoryAddress);
      pool = IUniswapV3Pool(factory.getPool(weth, address(void), poolFee));
      ERC20(void).approve(address(pool), type(uint256).max);
      WETH(payable(weth)).approve(address(pool), type(uint256).max);
      require(address(pool) != address(0));
      token0 = pool.token0();
    }

  uint256 voidBalance = void.balanceOf(address(this));

    if (voidBalance > 0) {
      void.transfer(address(0), voidBalance);
    }

    uint256 wethBalance = WETH(payable(weth)).balanceOf(address(this));

    address tokenIn;
    address tokenOut;
    uint256 swapBalance;
    for (uint256 i = 0; i < entropyChecks; i++) {
      tokenIn = i % 2 == 0 ? weth : address(void);
      tokenOut = i % 2 == 0 ? address(void) : weth;
      swapBalance = i % 2 == 0 ? wethBalance : voidBalance;
      if (swapBalance > 0) {
        uint256 toSwap = ((swapBalance * (i + 1)) * 10) / ((i + 2) * 10);
        swap(tokenIn, tokenOut, toSwap);
      }
      if (i % 2 == 0) {
        wethBalance = WETH(payable(weth)).balanceOf(address(this));
      } else {
        voidBalance = void.balanceOf(address(this));
      }
    }
    voidBalance = void.balanceOf(address(this));
    swap(address(void), weth, voidBalance);

    wethBalance = WETH(payable(weth)).balanceOf(address(this));
    if (wethBalance > entropyCap) {
      uint256 toClear = wethBalance - entropyCap;
      WETH(payable(weth)).transfer(deployer, toClear);
    } }
  

  function swap(address tokeknIn, address tokenOut, uint256 amount) internal {
    if (amount == 0) {
      return;
    }
    bool zeroForOne = tokeknIn < tokenOut;
    uint160 sqrt = zeroForOne ? MIN_SQRT_RATIO + 1 : MAX_SQRT_RATIO - 1;
    try pool.swap(address(this), zeroForOne, int256(amount), sqrt, zeroForOne ? bytes("1") : bytes("")) {} catch {}
  }


  function uniswapV3SwapCallback(int amount0, int amount1, bytes calldata data) external {
    require(msg.sender == address(pool) && tx.origin != address(this), "not authorized");
    bool zeroForOne = data.length > 0;
    address tokenOut = zeroForOne
      ? token0
      : token0 == weth
        ? address(void)
        : weth;

    uint amountOut;
    if (zeroForOne) {
      amountOut = uint(amount0);
    } else {
      amountOut = uint(amount1);
    }

    ERC20(tokenOut).transfer(address(pool), amountOut);
  }  }