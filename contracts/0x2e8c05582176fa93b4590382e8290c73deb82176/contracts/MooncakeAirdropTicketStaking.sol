pragma solidity ^0.8.0;
import "hardhat/console.sol";
import "@openzeppelin/contracts/utils/Context.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/math/SafeMath.sol";

contract MooncakeAirdropTicketStaking is Context, Ownable {
  uint256 public test;
  
  function testit() public {
    test = 123;
  }
}