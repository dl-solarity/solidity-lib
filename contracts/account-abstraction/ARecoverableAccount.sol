// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;

import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {IERC1271} from "@openzeppelin/contracts/interfaces/IERC1271.sol";
import {Initializable} from "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";

import {ERC7821} from "solady/src/accounts/ERC7821.sol";

import {AAccountRecovery} from "./AAccountRecovery.sol";
import {IAccount} from "../interfaces/account-abstraction/erc-4337/IAccount.sol";

/**
 * @notice EIP-7702/ERC-4337 Recoverable Account module
 *
 * A basic EIP-7702/ERC-4337 account implementation with ERC-7821 batching execution,
 * ERC-4337 sponsored transactions, and ERC-7947 recoverable trusted executor.
 *
 * IMPORTANT:
 * The initialization is not access controlled. If the EIP-7702 delegation is submitted by a relayer or
 * the initialization is done in a separate transaction, the authorization can be front-run and the account
 * initialized with a malicious trusted executor. Restrict the initializer, e.g. to `msg.sender == address(this)`.
 *
 * The EIP-7702 storage persists across delegations. The trusted executor and recovery providers stay active
 * after re-delegating back to this account, and a previous `Initializable` implementation may block the initialization.
 *
 * The EIP-7702 account key always retains full control. The recovery replaces only the trusted executor.
 *
 * The recovery providers must bind the proofs to the recovery subject, as `recoverAccess` is callable by anyone.
 *
 * The ERC-1271 `isValidSignature` accepts only the EIP-7702 account key signatures.
 */
abstract contract ARecoverableAccount is
    IAccount,
    IERC1271,
    Initializable,
    AAccountRecovery,
    ERC7821
{
    using Address for *;

    uint256 public constant SIG_VALIDATION_FAILED = 1;
    uint256 public constant SIG_VALIDATION_SUCCESS = 0;

    // bytes32(uint256(keccak256("solarity.contract.RecoverableAccount")) - 1)
    bytes32 private constant RECOVERABLE_ACCOUNT_STORAGE_SLOT =
        0x1de247bdf9b17d80bfda717f00d18263d357388b5e6386f32d078d21c211e49c;

    struct RecoverableAccountStorage {
        address entryPoint;
        address trustedExecutor;
    }

    error NotSelfCalled();
    error InvalidExecutor(address executor);

    event TrustedExecutorUpdated(
        address indexed oldTrustedExecutor,
        address indexed newTrustedExecutor
    );

    modifier onlySelfCalled() {
        _onlySelfCalled();
        _;
    }

    function __ARecoverableAccount_init(
        address entryPoint_,
        address trustedExecutor_
    ) internal onlyInitializing {
        _getRecoverableAccountStorage().entryPoint = entryPoint_;

        _updateTrustedExecutor(trustedExecutor_);
    }

    /**
     * @inheritdoc AAccountRecovery
     */
    function addRecoveryProvider(
        address provider_,
        bytes memory recoveryData_
    ) external payable virtual override onlySelfCalled {
        _addRecoveryProvider(provider_, recoveryData_, msg.value);
    }

    /**
     * @inheritdoc AAccountRecovery
     */
    function removeRecoveryProvider(
        address provider_
    ) external payable virtual override onlySelfCalled {
        _removeRecoveryProvider(provider_, msg.value);
    }

    /**
     * @inheritdoc AAccountRecovery
     */
    function recoverAccess(
        bytes memory subject_,
        address provider_,
        bytes memory proof_
    ) external virtual override returns (bool) {
        _validateRecovery(subject_, provider_, proof_);

        _recoverAccess(subject_);

        emit AccessRecovered(subject_);

        return true;
    }

    /**
     * @inheritdoc IAccount
     */
    function validateUserOp(
        PackedUserOperation calldata userOp_,
        bytes32 userOpHash_,
        uint256 missingAccountFunds_
    ) external virtual returns (uint256 validationData_) {
        _onlyEntryPoint();

        validationData_ = _validateSignature(userOp_, userOpHash_);

        _validateNonce(userOp_.nonce);

        _payPrefund(missingAccountFunds_);
    }

    /**
     * @notice The ERC-1271 signature validation. Only the EIP-7702 account key signatures are accepted.
     * @param hash_ the signed hash.
     * @param signature_ the signature of the hash.
     * @return The ERC-1271 magic value if the signature is valid, `0xffffffff` otherwise.
     */
    function isValidSignature(
        bytes32 hash_,
        bytes memory signature_
    ) public view virtual returns (bytes4) {
        (address recovered_, ECDSA.RecoverError error_, ) = ECDSA.tryRecover(hash_, signature_);

        if (error_ == ECDSA.RecoverError.NoError && recovered_ == address(this)) {
            return IERC1271.isValidSignature.selector;
        }

        return 0xffffffff;
    }

    /**
     * @notice A function to retrieve the current trusted executor.
     * @return The address of the current trusted executor.
     */
    function trustedExecutor() public view virtual returns (address) {
        return _getRecoverableAccountStorage().trustedExecutor;
    }

    /**
     * @inheritdoc IAccount
     */
    function entryPoint() public view virtual returns (address) {
        return _getRecoverableAccountStorage().entryPoint;
    }

    function _recoverAccess(bytes memory subject_) internal virtual {
        address newTrustedExecutor_ = abi.decode(subject_, (address));

        _updateTrustedExecutor(newTrustedExecutor_);
    }

    /**
     * @dev allow execution from address(this), trusted executor, and entrypoint
     */
    function _execute(
        bytes32,
        bytes calldata,
        Call[] calldata calls_,
        bytes calldata
    ) internal virtual override {
        if (
            msg.sender != address(this) &&
            msg.sender != trustedExecutor() &&
            msg.sender != entryPoint()
        ) {
            revert InvalidExecutor(msg.sender);
        }

        _execute(calls_, bytes32(0));
    }

    function _execute(
        address to_,
        uint256 value_,
        bytes calldata data_,
        bytes32
    ) internal virtual override {
        _beforeCall(to_, value_, data_);

        if (data_.length > 0) {
            to_.functionCallWithValue(data_, value_);
        } else {
            payable(to_).sendValue(value_);
        }

        _afterCall(to_, value_, data_);
    }

    function _updateTrustedExecutor(address newTrustedExecutor_) internal virtual {
        address oldTrustedExecutor_ = trustedExecutor();

        _getRecoverableAccountStorage().trustedExecutor = newTrustedExecutor_;

        emit TrustedExecutorUpdated(oldTrustedExecutor_, newTrustedExecutor_);
    }

    /**
     * @dev override this for a custom paymaster logic
     */
    function _payPrefund(uint256 missingAccountFunds_) internal virtual {
        if (missingAccountFunds_ != 0) {
            payable(msg.sender).sendValue(missingAccountFunds_);
        }
    }

    function _validateSignature(
        PackedUserOperation calldata userOp_,
        bytes32 userOpHash_
    ) internal virtual returns (uint256 validationData_) {
        (address recovered_, ECDSA.RecoverError error_, ) = ECDSA.tryRecover(
            userOpHash_,
            userOp_.signature
        );

        if (
            error_ == ECDSA.RecoverError.NoError &&
            (recovered_ == address(this) || recovered_ == trustedExecutor())
        ) {
            return SIG_VALIDATION_SUCCESS;
        }

        return SIG_VALIDATION_FAILED;
    }

    function _validateNonce(uint256 nonce_) internal view virtual {}

    function _beforeCall(address to_, uint256 value_, bytes memory data_) internal virtual {}

    function _afterCall(address to_, uint256 value_, bytes memory data_) internal virtual {}

    function _onlyEntryPoint() internal view {
        if (msg.sender != entryPoint()) revert NotAnEntryPoint(msg.sender);
    }

    function _onlySelfCalled() internal view {
        if (msg.sender != address(this)) revert NotSelfCalled();
    }

    function _getRecoverableAccountStorage()
        private
        pure
        returns (RecoverableAccountStorage storage _ras)
    {
        bytes32 slot_ = RECOVERABLE_ACCOUNT_STORAGE_SLOT;

        assembly {
            _ras.slot := slot_
        }
    }
}
