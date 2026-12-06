// SPDX-License-Identifier: MIT
pragma solidity ^0.8.22;

import {PoolMock} from "./PoolMock.sol";

contract PoolUpgradeMock is PoolMock {
    function addedFunction() external pure returns (uint256) {
        return 42;
    }
}
