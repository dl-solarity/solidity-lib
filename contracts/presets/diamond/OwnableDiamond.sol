// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;

import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";

import {Diamond} from "../../diamond/Diamond.sol";

/**
 * @notice The Diamond standard module
 *
 * The Ownable preset of Diamond proxy
 *
 * IMPORTANT:
 * The `__OwnableDiamond_init` is not access controlled and must be called in the deployment transaction,
 * otherwise the ownership can be front-run.
 */
contract OwnableDiamond is Diamond, OwnableUpgradeable {
    function __OwnableDiamond_init() public initializer {
        __Ownable_init(msg.sender);
    }

    /**
     * @notice The function to manipulate the Diamond contract, as defined in [EIP-2535](https://eips.ethereum.org/EIPS/eip-2535)
     * @param facets_ the array of actions to be executed against the Diamond
     */
    function diamondCut(Facet[] memory facets_) public onlyOwner {
        diamondCut(facets_, address(0), "");
    }

    /**
     * @notice The function to manipulate the Diamond contract, as defined in [EIP-2535](https://eips.ethereum.org/EIPS/eip-2535)
     * @param facets_ the array of actions to be executed against the Diamond
     * @param init_ the address of the init contract to be called via delegatecall
     * @param initData_ the data the init address will be called with
     */
    function diamondCut(
        Facet[] memory facets_,
        address init_,
        bytes memory initData_
    ) public onlyOwner {
        _diamondCut(facets_, init_, initData_);
    }
}
