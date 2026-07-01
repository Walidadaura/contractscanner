// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.13;

/**
 * @title FirstLaunch
 * @author SO Simulation Team
 * @notice 首次启动管理抽象合约
 * @dev 提供一次性启动功能，确保合约只能启动一次
 * 
 * @custom:security 启动后无法再次启动，确保时间戳的唯一性
 */
abstract contract FirstLaunch {
    uint40 public launchedAtTimestamp;

    function launch() internal {
        require(launchedAtTimestamp == 0, "Already launched");
        launchedAtTimestamp = uint40(block.timestamp);
    }
}