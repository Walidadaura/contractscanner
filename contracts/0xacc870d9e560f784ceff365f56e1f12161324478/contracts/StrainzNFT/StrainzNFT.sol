// SPDX-License-Identifier: MIT

pragma solidity ^0.8.0;

import "./StrainzDNA.sol";
import "@openzeppelin/contracts/utils/Counters.sol";
import "@openzeppelin/contracts/token/ERC721/extensions/ERC721Enumerable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "./StrainMetadata.sol";
import "../v2/IStrainzV2.sol";
import "../StrainzAccessory.sol";
import "../StrainzTokens/StrainzToken.sol";
import "../StrainzTokens/SeedzToken.sol";

contract StrainzNFT is ERC721Enumerable, StrainzDNA, IStrainMetadata, Ownable {


    using Counters for Counters.Counter;
    Counters.Counter private _tokenIdCounter;

    event Minted(uint tokenId);
    event Breed(uint parent1, uint parent2, uint child);
    event Composted(uint tokenId);
    event StrainModified(uint tokenId);


    uint public wateringPenaltyPerDay = 10; // %
    uint public growFactor = 823529412;
    uint public compostFactor = 10;
    uint public breedingCostFactor = 20;
    uint public breedFertilizerCost = 1000000000000000000000;
    uint public breedPercent = 25; // %
    uint public colorCost = 50;
    uint public nameCost = 100;


    mapping(uint => StrainMetadata) public strainData;

    address public migrator;

    modifier onlyMigrator() {
        require(msg.sender == migrator);
        _;
    }

    function setMigrator(address _migrator) public onlyOwner {
        migrator = _migrator;
    }

    StrainzToken public strainzToken;
    SeedzToken public seedzToken;
    StrainzAccessory public accessory;


    constructor(StrainzToken _strainz, SeedzToken _seedz, StrainzAccessory _accessory) ERC721("Strainz", "STRAINZ") {
        strainzToken = _strainz;
        seedzToken = _seedz;
        accessory = _accessory;
    }
    function _baseURI() internal pure override returns (string memory) {
        return "https://api.v3.strainz.tech/strain/";
    }

    function tokenCount() public view returns (uint){
        return _tokenIdCounter.current();
    }


    function mintTo(address receiver, string memory prefix, string memory postfix, uint dna, uint generation, uint growRate) private returns (uint) {
        _tokenIdCounter.increment();
        uint tokenId = _tokenIdCounter.current();
        _mint(receiver, tokenId);
        strainData[tokenId] = StrainMetadata(tokenId, prefix, postfix, dna, generation, growRate, block.timestamp, max(100, growRate * breedingCostFactor));
        emit Minted(tokenId);
        return tokenId;
    }



    // breed two strainz
    function breed(uint _first, uint _second, bool breedFertilizer) public {
        require(ownerOf(_first) == msg.sender && ownerOf(_second) == msg.sender);

        StrainMetadata storage strain1 = strainData[_first];
        StrainMetadata storage strain2 = strainData[_second];

        uint strainzCost = (strain1.breedingCost + strain2.breedingCost) / 2;

        // Burn cost
        strainzToken.burnFrom(msg.sender, strainzCost * 10000);
        uint averageGrowRate = (strain1.growRate + strain2.growRate) / 2;
        uint newStrainId = mixBreedMint(strain1, strain2);

        // Burn fertilizer cost
        if (breedFertilizer) {
            require(averageGrowRate > 128);
            seedzToken.burnFrom(msg.sender, breedFertilizerCost);
            accessory.breedAccessories(strain1.id, strain2.id, newStrainId);
        }


        emit Breed(strain1.id, strain2.id, newStrainId);

    }

    function mixBreedMint(StrainMetadata storage strain1, StrainMetadata storage strain2) private returns (uint) {
        uint newDNA = mixDNA(strain1.dna, strain2.dna);
        uint generation = max(strain1.generation, strain2.generation) + 1;

        bool mix = block.number % 2 == 0;

        strain1.breedingCost = strain1.breedingCost + strain1.growRate * breedingCostFactor;
        strain2.breedingCost = strain2.breedingCost + strain2.growRate * breedingCostFactor;

        return mintTo(
            msg.sender,
            mix ? strain1.prefix : strain2.prefix,
            mix ? strain2.postfix : strain1.postfix,
            newDNA, generation,
            mixStat(strain1.growRate, strain2.growRate)
        );
    }


    function compost(uint strainId) public {
        require(ownerOf(strainId) == msg.sender);
        StrainMetadata storage strain = strainData[strainId];
        accessory.detachAll(strainId);
        _burn(strainId);
        seedzToken.mint(msg.sender, strain.growRate * 1e18 * compostFactor / 100);
        emit Composted(strainId);
    }

    function getWateringCost(uint tokenId) public view returns (uint) {
        StrainMetadata storage strain = strainData[tokenId];
        uint currentGrowRate = getCurrentGrowRateForPlant(tokenId);

        uint diff = strain.growRate - currentGrowRate;

        uint amountOfPlants = balanceOf(ownerOf(tokenId));
        uint penalty = 1;
        if (amountOfPlants > 250) {
            penalty = 9;
        } else if (amountOfPlants > 200) {
            penalty = 8;
        } else if (amountOfPlants > 100) {
            penalty = 7;
        } else if (amountOfPlants > 50) {
            penalty = 6;
        } else if (amountOfPlants > 25) {
            penalty = 5;
        } else if (amountOfPlants > 10) {
            penalty = 3;
        } else if (amountOfPlants > 5) {
            penalty = 2;
        }

        return penalty * diff * 10000;
    }

    function harvestAndWaterAll() public {
        uint numberOfTokens = balanceOf(msg.sender);
        require(numberOfTokens > 0);
        uint sum = 0;
        for (uint i = 0; i < numberOfTokens; i++) {
            StrainMetadata storage strain = strainData[tokenOfOwnerByIndex(msg.sender, i)];
            sum += harvestableAmount(strain.id) - getWateringCost(strain.id);
            strain.lastHarvest = block.timestamp;
        }
        strainzToken.mint(msg.sender, sum);
    }


    function harvestableAmount(uint tokenId) public view returns (uint) {
        StrainMetadata storage strain = strainData[tokenId];
        uint timeSinceLastHarvest = block.timestamp - strain.lastHarvest;

        uint fertilizerBonus = seedzToken.getHarvestableFertilizerAmount(tokenId, strain.lastHarvest);

        uint accessoryBonus = accessory.getHarvestableAccessoryAmount(tokenId, timeSinceLastHarvest);

        uint accumulatedAmount = getAccumulatedHarvestAmount(strain);

        return accumulatedAmount + (fertilizerBonus * 10000) + (accessoryBonus * 10000);
    }

    function getAccumulatedHarvestAmount(StrainMetadata storage strain) private view returns (uint) {
        uint wateringRange = min(block.timestamp - strain.lastHarvest, 9 days);

        uint growRate = strain.growRate * growFactor * 10000;

        uint harvestableSum = (((20 * growRate * wateringRange * 1 days) - (growRate * wateringRange * wateringRange))) / (20 * 1 days * 1 days) / 1000000000;

        uint stagnationSum = 0;
        if (block.timestamp - strain.lastHarvest > 9 days) {
            stagnationSum = (block.timestamp - strain.lastHarvest + 9 days) * growRate * 10 / 100000000000 days;
        }
        return harvestableSum + stagnationSum;
    }

    function getCurrentGrowRateForPlant(uint plantId) public view returns (uint) {
        StrainMetadata storage strain = strainData[plantId];
        uint timeSinceLastWatering = min(block.timestamp - strain.lastHarvest, 9 days);
        return max(1, strain.growRate - (strain.growRate * wateringPenaltyPerDay * timeSinceLastWatering / 100 days));
    }

    function changeColor(uint tokenId, uint red, uint green, uint blue) public {
        require(ownerOf(tokenId) == msg.sender);

        // Burn cost
        seedzToken.burnFrom(msg.sender, colorCost * 1e18);

        StrainMetadata storage strain = strainData[tokenId];
        uint newDNA = setColor(strain.dna, red, green, blue);
        strainData[tokenId].dna = newDNA;
        emit StrainModified(tokenId);
    }


    function changeName(uint tokenId, string calldata prefix, string calldata postfix) public {
        require(ownerOf(tokenId) == msg.sender);
        uint preLength = bytes(prefix).length;
        uint postLength = bytes(postfix).length;
        require(preLength > 1 && preLength <= 16 && postLength > 1 && postLength <= 16);

        // Burn cost
        seedzToken.burnFrom(msg.sender, nameCost * 1e18);
        strainData[tokenId].prefix = prefix;
        strainData[tokenId].postfix = postfix;
        emit StrainModified(tokenId);
    }

    function max(uint a, uint b) private pure returns (uint) {
        if (a > b) {
            return a;
        } else return b;
    }

    function min(uint a, uint b) private pure returns (uint) {
        if (a < b) {
            return a;
        } else return b;
    }

    function mixStat(uint rate1, uint rate2) private view returns (uint) {
        uint average = (rate1 + rate2) / 2;
        return max(1, average * (100 - breedPercent) / 100);
    }

    function migrate(address user, IStrainzNFTV2 nftV2, IAccessoryV2 accessoryV2) public onlyMigrator {
        uint numberOfStrainz = min(50, nftV2.balanceOf(user));

        uint[] memory oldIds = new uint[](numberOfStrainz);
        uint[] memory newIds = new uint[](numberOfStrainz);

        //migrate NFT
            for (uint i = 0; i < numberOfStrainz; i++) {
                oldIds[i] = nftV2.tokenOfOwnerByIndex(user, 0);
                // always the first token, because it gets transferred
                StrainMetadata memory strain = getV2Strain(oldIds[i], nftV2);
                // burn v2
                nftV2.transferFrom(user, address(this), oldIds[i]);
                // mint v3
                newIds[i] = mintTo(user, strain.prefix, strain.postfix, strain.dna, strain.generation, strain.growRate);
                strainData[newIds[i]].breedingCost = strain.breedingCost;

            }

        // accessories
        accessory.migrateMint(oldIds, newIds, accessoryV2);
    }

    function getV2Strain(uint strainId, IStrainzNFTV2 nftV2) private view returns (StrainMetadata memory) {
        (uint id,
        string memory prefix,
        string memory postfix,
        uint dna,
        uint generation,
        uint growRate, // 0-255
        uint lastHarvest,
        uint breedingCost) = nftV2.strainData(strainId);

        return StrainMetadata(id, prefix, postfix, dna, generation, max(1, growRate), lastHarvest, breedingCost);
    }

    function setGrowFactor(uint newGrowFactor) public onlyOwner {
        growFactor = newGrowFactor;
    }

    function setCompostFactor(uint newCompostFactor) public onlyOwner {
        compostFactor = newCompostFactor;
    }

    function setBreedFertilizerCost(uint newBreedFertilizerCost) public onlyOwner {
        breedFertilizerCost = newBreedFertilizerCost;
    }

    function setBreedingCostFactor(uint newBreedingCostFactor) public onlyOwner {
        breedingCostFactor = newBreedingCostFactor;
    }

    function setColorCost(uint newCost) public onlyOwner {
        colorCost = newCost;
    }

    function setNameCost(uint newCost) public onlyOwner {
        nameCost = newCost;
    }

    function setBreedPercent(uint newPercent) public onlyOwner {
        breedPercent = newPercent;
    }

    // mint promotional unique strainz (will get custom images)
    function mintPromotion(address receiver, string memory prefix, string memory postfix, uint dna) public onlyOwner {
        mintTo(receiver, prefix, postfix, dna, 0, 255);
    }

}
