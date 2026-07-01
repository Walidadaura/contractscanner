// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "./TokenVesting.sol";

contract VLaunch2 is ERC20 {
  struct Allocation {
    address privateRound;
    address freeido;
    address idoLocked;
    address futureDrop;
    address liquidity;
    address stakingRewards;
    address reserve;
    address advisors;
    address team;
  }

  /**
   * @dev Mints total supply of tokens and transfers them to `owner`.
   *
   * See {ERC20-constructor}.
   */
  constructor(address owner, Allocation memory allocation) ERC20("VLaunch", "VPAD") {
    _mint(allocation.privateRound, 100_000_000e18);
    _mint(allocation.freeido, 30_000_000e18);
    _mint(allocation.liquidity, 50_000_000e18);
    _mint(allocation.stakingRewards, 180_000_000e18);

    TokenVesting _idoLocked = new TokenVesting(
      owner,
      allocation.idoLocked,
      1640383200,
      730 days,
      1096 days,
      true
    );
    _mint(address(_idoLocked), 20_000_000e18);

    TokenVesting _futureDrop = new TokenVesting(
      owner,
      allocation.futureDrop,
      1640383200,
      730 days,
      1278 days,
      true
    );
    _mint(address(_futureDrop), 30_000_000e18);

    TokenVesting _reserve = new TokenVesting(
      owner,
      allocation.reserve,
      1640383200,
      730 days,
      1461 days,
      true
    );
    _mint(address(_reserve), 30_000_000e18);

    TokenVesting _advisors = new TokenVesting(
      owner,
      allocation.advisors,
      1640383200,
      365 days,
      730 days,
      true
    );
    _mint(address(_advisors), 10_000_000e18);

    TokenVesting _team = new TokenVesting(
      owner,
      allocation.team,
      1640383200,
      730 days,
      1278 days,
      true
    );
    _mint(address(_team), 50_000_000e18);
  }
}
