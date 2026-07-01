// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.20;

/**
 * @title IProject
 * @author SO Simulation Team
 * @notice 项目合约接口
 * @dev 定义了项目相关地址的查询接口，包括：
 *      - 节点分红地址
 *      - 营销地址
 *      - 生态基金地址
 *      - 技术团队地址
 *      - 酒会运营地址
 *      - 联创分红地址
 */
interface IProject {
    function nodeDividend() external view returns (address);
    function incentivePoolAddress() external view returns (address);
    function techTeam() external view returns (address);
    function eventTeam() external view returns (address);
    function founderPool() external view returns (address);
    function cumulativeAddress() external view returns (address);
}