// SPDX-License-Identifier: Unlicense
//...........................................................................\\
//...........................................................................\\
//.                                                                         .\\
//.                                   ....                                  .\\
//.                        ...:-+%%%%%%%%%#****=:...                        .\\
//.                     ..-+%%%%%%%%%%%+.........+#+:.                      .\\
//.                   .:*%%%%%%%%%%%%#:.*#%%%%%*:..*%#+..                   .\\
//.                 .-#%%%%%%%%%%%%%%+=%%=:=#%%%%*..*%%%=.                  .\\
//.               .:*%%%%%%%%%%%%%%%%#%%%%%-.:%%%%+..%%%%%-..               .\\
//.              .=%%%%%%%%%%%%%%%%%%%%%%%%%-.=%%%*..%%%%%%*:.              .\\
//.             .*%%%%%%%%%%%%%%%%%%%%%%%%%%=.*%%%*.-%%%%%%%#:.             .\\
//.           .:*%%%%%%%%%%#*#%%%%%%%%%%%%%#:#%%%%.:#%%%%%%%%%:.            .\\
//.          ..%%%%%%%%%%%:  .+%%%%%%%%%%%%%%%%%%.-%%%%%%%%%%%%-.           .\\
//.         .=%%%%%%%%%%%%+..:#%%%%%%%%%%%%%%%#+=%%%%%%%%%%%%%%#:.          .\\
//.       .-#%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%+.          .\\
//.      .#%%%*...:=%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%:          .\\
//.      :%%%%%=   .-%%+..            .:%%%%%%%%%%%%%%%%%%%%%%%%%=.         .\\
//.       -#%#-    .:+*####*=--:..       ..+%%%%%%%%%%%%%%%%%%%%%%.         .\\
//.       .:*%-.   .-+++=-....:=+*-.        .+%%%%%%%%%%%%%%%%%%%%:         .\\
//.         .=%#+.......::-=##=.....         .:#%%%%%%%%%%%%%%%%%%:         .\\
//.           .-%%%*..        .=%=.           ..#%%%%%%%%%%%%%%%%%:         .\\
//.              .-##%%%%%%#*=-::...            -%%%%%%%%%%%%%%%%%:         .\\
//.                  ...-=++*%%%%%%+:.          .%%%%%%%%%%%%%%%%%.         .\\
//.                         ...-+%%%%#-.        .%%%%%%%%%%%%%%%%+.         .\\
//.                             ..*%%%%+        .%%%%%%%%%%%%%%%%:          .\\
//.                                .%%%%#.      .%%%%%%%%%%%%%%%+.          .\\
//.                                 :%%%%+.    .+%%%%%%%%%%%%%%#:.          .\\
//.                                 .+%%%#.   .:%%%%%%%%%%%%%%%-.           .\\
//.                                 .=%%%#:  ..*%%%%%%%%%%%%%%:.            .\\
//.                                 .=%%%#.  .+%%%%%%%%%%%%%%:              .\\
//.                                 .+%%%*...*%%%%%%%%%%%%%*:.              .\\
//.                                .-%%%%:.-%%%%%%%%%%%%%%=.                .\\
//.           ...                ..+%%%%::*%%%%%%%%%%%%%+..                 .\\
//.           ..--....        ...=%%%%%-#%%%%%%%%%%%%%*..                   .\\
//.              .-#*-::....::=#%%%%%%%%%%%%%%%%%%%#-.                      .\\
//.                ..-+#%%%%%%%%%%%%%%%%%%%%%%%#+-..                        .\\
//.                   ...:-+#%%%%%%%%%%%%%#=-:...                           .\\
//.                            .........                                    .\\
//.                                                                         .\\
//...........................................................................\\
//                                                                           \\
//  I'm indexing my bags and trying to get (and keep) more of my             \\
//  existing investments on Base actively earning at this time.              \\
//                                                                           \\
//  To this end I'm creating a small network of tokens that I will           \\
//  use to expose and arbitrage this liquidity using several DEXes.          \\
//                                                                           \\
//  Tokens will be broken into indices to group industry or narrative        \\
//  related market indicators and manage volatility. The following           \\
//  tokens will be deployed immediately on launch:                           \\
//                                                                           \\
//      FUN - Feral USD Network                                              \\
//      FBI - Feral Business Index                                           \\
//      FML - Feral Meme List                                                \\
//      FAT - Feral AI Tokens                                                \\
//      FIVE - Feral Index of Virtual Entities                               \\
//                                                                           \\
//  This should give any concerned parties a clear indication of             \\
//  what is being done as I configure and deploy the ecosystem.              \\
//                                                                           \\
//      * These Tokens Are Not Deployed For Sale To Stackers *               \\
//                                                                           \\
//  Facilitating MEV and MM bots for fees on otherwise idle bags is          \\
//  the target market for this deployment. And of course honest volume       \\
//  bots. Also transaction bundlers and small-to-medium arbitrageurs.        \\
//                                                                           \\
//  I may implement some sort of triangle watcher to help keep things        \\
//  in order later, however the deployment strategy is to leave the MEV      \\
//  in the market so that active bots and traders will work the indices.     \\
//                                                                           \\
//  If there is imbalance in an index or unexpected volatility there         \\
//  may be manual compensation or correction. Where possible I will          \\
//  capture opportunity costs, and I will adjust LP composition as well      \\
//  as circulation over time as the markets offered begin to see usage.      \\
//                                                                           \\
//  Clean, simple contracts and shaped V3 liquidity pools are the tools      \\
//  selected to manage this project. Trade through with no mid-transaction   \\
//  surprises and I will maintain focus on the following:                    \\
//                                                                           \\
//      Low Fees                                                             \\
//      Token Throughput                                                     \\
//      Diversification                                                      \\
//      Market Resilience                                                    \\
//      Volatility Capture                                                   \\
//                                                                           \\
//  I expect to be high, and also perform well on these metrics.             \\
//                                             Happy Trading!                \\
//...........................................................................\\
//...........................................................................\\
pragma solidity ^0.8.32;

contract Feral_Token_Simple {

    string public name = "Feral Index of VIRTUAL Entities";
    string public symbol = "FIVE";

    uint8 public decimals = 18;  
    uint256 public totalSupply = 0;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping (address => uint256)) public allowance;

    event Approval(address indexed owner, address indexed spender, uint _amount);
    event Transfer(address indexed owner, address indexed receiver, uint _amount);

    constructor () {
        totalSupply = 1e27;
        balanceOf[msg.sender] = totalSupply;
        emit Transfer (address(0), msg.sender, totalSupply);
    }

    function approve (address _spender, uint256 _amount) public returns (bool) {
        allowance[msg.sender][_spender] = _amount;
        emit Approval (msg.sender, _spender, allowance[msg.sender][_spender]);
        return true;
    }  

    function transfer (address _destination, uint256 _amount) public returns (bool) {
        return transferPerform(msg.sender, _destination, _amount);
    }

    function transferFrom (address _source, address _destination, uint256 _amount) public returns (bool) {
        require (_amount <= allowance[_source][msg.sender], "Requested Transfer Exceeds Allowance");
        allowance[_source][msg.sender] -= _amount;
        return transferPerform(_source, _destination, _amount);
    }

    function transferPerform (address _source, address _destination, uint256 _amount) private returns (bool) {
        require (_amount > 0, "Cannot Transfer Zero Tokens");
        require (_amount <= balanceOf[_source], "Requested Transfer Exceeds Balance");
        balanceOf[_source] -= _amount;
        balanceOf[_destination] += _amount;
        emit Transfer (_source, _destination, _amount);
        return true;
    }
}