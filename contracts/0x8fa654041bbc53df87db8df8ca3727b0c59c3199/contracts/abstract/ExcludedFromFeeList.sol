// SPDX-License-Identifier: MIT
pragma solidity >=0.8.17;

import {Owned} from "solmate/src/auth/Owned.sol";

/**
 * @title ExcludedFromFeeList
 * @author SO Simulation Team
 * @notice 费用豁免列表管理抽象合约
 * @dev 提供管理免手续费地址列表的功能：
 *      - 添加/移除免手续费地址
 *      - 批量添加免手续费地址
 *      - 查询地址是否免手续费
 * 
 * @custom:security 所有操作都需要 owner 权限
 */
abstract contract ExcludedFromFeeList is Owned {
    /// @notice 地址是否免手续费映射
    mapping(address => bool) internal _isExcludedFromFee;

    /// @notice 地址被添加到免手续费列表时触发
    event ExcludedFromFee(address account);
    /// @notice 地址从免手续费列表移除时触发
    event IncludedToFee(address account);

    /**
     * @notice 查询地址是否免手续费
     * @param account 要查询的地址
     * @return 如果地址免手续费返回 true，否则返回 false
     */
    function isExcludedFromFee(address account) public view returns (bool) {
        return _isExcludedFromFee[account];
    }

    /**
     * @notice 将地址添加到免手续费列表
     * @param account 要添加的地址
     */
    function excludeFromFee(address account) public onlyOwner {
        _isExcludedFromFee[account] = true;
        emit ExcludedFromFee(account);
    }

    /**
     * @notice 将地址从免手续费列表移除
     * @param account 要移除的地址
     */
    function includeInFee(address account) public onlyOwner {
        _isExcludedFromFee[account] = false;
        emit IncludedToFee(account);
    }

    /**
     * @notice 批量将地址添加到免手续费列表
     * @param accounts 要添加的地址数组
     */
    function excludeMultipleAccountsFromFee(address[] calldata accounts) public onlyOwner {
        uint256 len = uint256(accounts.length);
        for (uint256 i = 0; i < len;) {
            _isExcludedFromFee[accounts[i]] = true;
            unchecked {
                ++i;
            }
        }
    }
}