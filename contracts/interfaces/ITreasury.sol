// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface ITreasury {
    function deposit() external payable;
    function withdraw(uint256 tokenAmount) external;
    function releaseFunds(address recipient, uint256 amount, uint8 categoryInt) external;
    function setTimelock(address _timelock) external;
}
