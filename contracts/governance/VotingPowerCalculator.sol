// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/utils/math/Math.sol";

library VotingPowerCalculator {
    function calculateVotingPower(uint256 rawVotes) internal pure returns (uint256) {
        return Math.sqrt(rawVotes);
    }
}
