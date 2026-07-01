// SPDX-License-Identifier: MIT

pragma solidity ^0.8.0;


import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "../StrainzNFT/StrainzNFT.sol";
import "../Allowed.sol";

contract StrainzToken is ERC20, Allowed {



    constructor()  ERC20("Strainz", "STRAINZ") {
    }




    function decimals() public pure override returns(uint8) {
        return 4;
    }

    function mint(address receiver, uint amount) public onlyAllowed {
        _mint(receiver, amount);
    }

    function burnFrom(address from, uint amount) public onlyAllowed {
        _burn(from, amount);
    }

    function burn(uint amount) public {
        _burn(msg.sender, amount);
    }

}
