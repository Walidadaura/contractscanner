// SPDX-License-Identifier: BUSL-1.1

pragma solidity 0.8.20;

import {VRFConsumerBaseV2Plus} from "@chainlink/contracts/src/v0.8/vrf/dev/VRFConsumerBaseV2Plus.sol";
import {VRFV2PlusClient} from "@chainlink/contracts/src/v0.8/vrf/dev/libraries/VRFV2PlusClient.sol";

interface ILotteryToken {
    function draw(uint256 randomWord) external;
}

contract VRFD20 is VRFConsumerBaseV2Plus {
    ILotteryToken immutable private _lottery;

    // Your subscription ID.
    uint256 public s_subscriptionId;

    // Sepolia coordinator. For other networks,
    // see https://docs.chain.link/vrf/v2-5/supported-networks#configurations
    address public vrfCoordinator;

    // The gas lane to use, which specifies the maximum gas price to bump to.
    // For a list of available gas lanes on each network,
    // see https://docs.chain.link/vrf/v2-5/supported-networks#configurations
    bytes32 public s_keyHash;

    // Depends on the number of requested values that you want sent to the
    // fulfillRandomWords() function. Storing each word costs about 20,000 gas,
    // so 40,000 is a safe default for this example contract. Test and adjust
    // this limit based on the network that you select, the size of the request,
    // and the processing of the callback request in the fulfillRandomWords()
    // function.

    // gas limit estimate = 99500
    uint32 public callbackGasLimit = 500_000;

    // The default is 3, but you can set this higher.
    uint16 public requestConfirmations = 5;

    // For this example, retrieve 1 random value in one request.
    // Cannot exceed VRFCoordinatorV2_5.MAX_NUM_WORDS.
    uint32 public numWords = 1;

    event RequestDraw(uint256 indexed requestId);
    event DrawFulfilled(uint256 indexed requestId);

    constructor(
        address _vrfCoordinator,
        bytes32 keyHash,
        uint256 subscriptionId,
        address lotteryToken
    ) VRFConsumerBaseV2Plus(_vrfCoordinator) {
        require(lotteryToken != address(0), "VRFD20: lottery token is the zero address");
        require(_vrfCoordinator != address(0), "VRFD20: vrf coordinator is the zero address");

        vrfCoordinator = _vrfCoordinator;
        s_keyHash = keyHash;
        s_subscriptionId = subscriptionId;
        _lottery = ILotteryToken(lotteryToken);
    }

    function request() external {
        require(msg.sender == address(_lottery), "CONSUMER: only lottery can request");

        // Will revert if subscription is not set and funded.
        uint256 requestId = s_vrfCoordinator.requestRandomWords(
            VRFV2PlusClient.RandomWordsRequest({
                keyHash: s_keyHash,
                subId: s_subscriptionId,
                requestConfirmations: requestConfirmations,
                callbackGasLimit: callbackGasLimit,
                numWords: numWords,
                extraArgs: VRFV2PlusClient._argsToBytes(
            // Set nativePayment to true to pay for VRF requests with Sepolia ETH instead of LINK
                    VRFV2PlusClient.ExtraArgsV1({nativePayment: true})
                )
            })
        );

        emit RequestDraw(requestId);
    }

    function fulfillRandomWords(
        uint256 _requestId,
        uint256[] calldata _randomWords
    ) internal override {
        _lottery.draw(_randomWords[0]);
        emit DrawFulfilled(_requestId);
    }
}
