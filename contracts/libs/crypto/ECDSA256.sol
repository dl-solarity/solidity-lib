// SPDX-License-Identifier: MIT
// Reference: https://github.com/OpenZeppelin/openzeppelin-contracts/blob/v5.1.0/contracts/utils/cryptography/P256.sol
pragma solidity ^0.8.21;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {EC256} from "./EC256.sol";

/**
 * @notice Cryptography module
 *
 * This library provides functionality for ECDSA verification over any 256-bit curve.
 *
 * P-256 signatures are verified via the EIP-7951 precompile if present, falling back to the Solidity implementation.
 * The precompile presence is checked with a known-valid signature of the generator public key (`h = 1`, `k = 2`).
 *
 * For more information, please refer to the OpenZeppelin documentation.
 */
library ECDSA256 {
    using EC256 for *;

    uint256 private constant P256_VERIFY = 0x100;

    uint256 private constant P256_P =
        0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFF;
    uint256 private constant P256_A =
        0xFFFFFFFF00000001000000000000000000000000FFFFFFFFFFFFFFFFFFFFFFFC;
    uint256 private constant P256_B =
        0x5AC635D8AA3A93E7B3EBBD55769886BC651D06B0CC53B0F63BCE3C3E27D2604B;
    uint256 private constant P256_GX =
        0x6B17D1F2E12C4247F8BCE6E563A440F277037D812DEB33A0F4A13945D898C296;
    uint256 private constant P256_GY =
        0x4FE342E2FE1A7F9B8EE7EB4A7C0F9E162BCE33576B315ECECBB6406837BF51F5;
    uint256 private constant P256_N =
        0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551;

    uint256 private constant P256_PROBE_R =
        0x7CF27B188D034F7E8A52380304B51AC3C08969E277F21B35A60B48FC47669978;
    uint256 private constant P256_PROBE_S =
        0xBE793D8BC681A7BFC5291C01825A8D61BEB832480F84DCDD4CE289DFA1E4DF65;

    error LengthIsNot64();

    /**
     * @notice The function to verify the ECDSA signature
     * @param ec the 256-bit curve parameters.
     * @param hashedMessage_ the already hashed message to be verified.
     * @param signature_ the ECDSA signature. Equals to `bytes(r) + bytes(s)`.
     * @param pubKey_ the full public key of a signer. Equals to `bytes(x) + bytes(y)`.
     *
     * Note that signatures only from the lower part of the curve are accepted.
     * If your `s > n / 2`, change it to `s = n - s`.
     */
    function verify(
        EC256.Curve memory ec,
        bytes32 hashedMessage_,
        bytes memory signature_,
        bytes memory pubKey_
    ) internal view returns (bool) {
        unchecked {
            uint256 r_;
            uint256 s_;
            EC256.APoint memory p_;

            (r_, s_) = _split(signature_);
            (p_.x, p_.y) = _split(pubKey_);

            if (!_isProperSignature(ec, r_, s_) || !ec.isOnCurve(p_)) {
                return false;
            }

            if (_isP256(ec)) {
                if (_p256Verify(hashedMessage_, r_, s_, p_.x, p_.y)) {
                    return true;
                }

                if (
                    _p256Verify(bytes32(uint256(1)), P256_PROBE_R, P256_PROBE_S, P256_GX, P256_GY)
                ) {
                    return false;
                }
            }

            uint256 u1_;
            uint256 u2_;

            {
                uint256 w_ = Math.invModPrime(s_, ec.n);
                u1_ = mulmod(uint256(hashedMessage_), w_, ec.n);
                u2_ = mulmod(r_, w_, ec.n);
            }

            EC256.JPoint memory point_ = ec.jMultShamir2(
                ec.jbasepoint(),
                p_.toJacobian(),
                u1_,
                u2_
            );

            return _xModNEqualsR(ec, point_, r_);
        }
    }

    /**
     * @dev Checks `x / z^2 mod n == r` without inversion by trying every `r + k * n < p`.
     */
    function _xModNEqualsR(
        EC256.Curve memory ec,
        EC256.JPoint memory point_,
        uint256 r_
    ) private pure returns (bool) {
        unchecked {
            if (point_.z == 0) {
                return false;
            }

            uint256 zz_ = mulmod(point_.z, point_.z, ec.p);

            for (uint256 candidate_ = r_; candidate_ < ec.p;) {
                if (mulmod(candidate_, zz_, ec.p) == point_.x) {
                    return true;
                }

                uint256 next_ = candidate_ + ec.n;

                if (next_ < candidate_) {
                    break;
                }

                candidate_ = next_;
            }

            return false;
        }
    }

    /**
     * @dev Calls the EIP-7951 precompile. Returns false if the precompile is absent.
     */
    function _p256Verify(
        bytes32 hashedMessage_,
        uint256 r_,
        uint256 s_,
        uint256 x_,
        uint256 y_
    ) private view returns (bool result_) {
        assembly ("memory-safe") {
            let ptr_ := mload(0x40)

            mstore(ptr_, hashedMessage_)
            mstore(add(ptr_, 0x20), r_)
            mstore(add(ptr_, 0x40), s_)
            mstore(add(ptr_, 0x60), x_)
            mstore(add(ptr_, 0x80), y_)
            mstore(0x00, 0)

            let success_ := staticcall(gas(), P256_VERIFY, ptr_, 0xa0, 0x00, 0x20)

            result_ := and(success_, eq(mload(0x00), 1))
        }
    }

    /**
     * @dev Checks if the curve is P-256.
     */
    function _isP256(EC256.Curve memory ec) private pure returns (bool) {
        return
            ec.p == P256_P &&
            ec.a == P256_A &&
            ec.b == P256_B &&
            ec.gx == P256_GX &&
            ec.gy == P256_GY &&
            ec.n == P256_N;
    }

    /**
     * @dev Checks if (r, s) is a proper signature.
     * In particular, this checks that `s` is in the "lower-range", making the signature non-malleable
     */
    function _isProperSignature(
        EC256.Curve memory ec,
        uint256 r_,
        uint256 s_
    ) private pure returns (bool) {
        return r_ > 0 && r_ < ec.n && s_ > 0 && s_ <= (ec.n >> 1);
    }

    /**
     * @dev Helper function for splitting bytes into two uint256 values. Used for 64-byte signatures and public keys
     */
    function _split(
        bytes memory from2_
    ) private pure returns (uint256 leftPart_, uint256 rightPart_) {
        unchecked {
            if (from2_.length != 64) revert LengthIsNot64();

            assembly ("memory-safe") {
                leftPart_ := mload(add(from2_, 32))
                rightPart_ := mload(add(from2_, 64))
            }

            return (leftPart_, rightPart_);
        }
    }
}
