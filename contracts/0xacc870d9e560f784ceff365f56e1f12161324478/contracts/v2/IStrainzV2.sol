// SPDX-License-Identifier: MIT
pragma solidity ^0.8.0;
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/IERC721Enumerable.sol";
import "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import "../StrainzNFT/StrainMetadata.sol";

abstract contract IStrainzTokenV2 is IERC20 {
    function burn(uint amount) public virtual;
}

abstract contract ISeedzTokenV2 is IERC20 {
    struct UserInfo {
        uint256 amount;     // How many LP tokens the user has provided.
        uint256 rewardDebt; // Reward debt. See explanation below.
    }

    mapping(uint256 => mapping(address => UserInfo)) public userInfo;

    function withdraw(uint256 _pid, uint256 _amount) public virtual;

}
abstract contract IAccessoryV2 is IERC721Enumerable, IERC721Receiver {
    function getAccessoriesByStrainId(uint strainId) public virtual view returns (uint[] memory);
    mapping(uint => uint) public accessoryTypeByTokenId;
}

abstract contract IStrainzNFTV2 is IERC721Enumerable, IStrainMetadata {
    function harvestAndWaterAll() public virtual;

    mapping(uint => StrainMetadata) public strainData;
}

abstract contract IStrainzMarketplaceV2 {
    enum TradeStatus {
        Open, Closed, Cancelled
    }
    struct ERC721Trade {
        uint id;
        address poster;
        address nftContractAddress;
        uint tokenId;
        uint strainzTokenPrice;
        TradeStatus status;
        address buyer;
    }
    function getTradeCount() public virtual view returns (uint);

    mapping(uint => ERC721Trade) public erc721Trades;

}

