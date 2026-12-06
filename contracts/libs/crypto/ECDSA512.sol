// SPDX-License-Identifier: MIT
pragma solidity ^0.8.21;

import {call512, uint512, U512} from "../bn/U512.sol";
import {MemoryUtils} from "../utils/MemoryUtils.sol";

/**
 * @notice Cryptography module
 *
 * This library provides functionality for ECDSA verification over any 512-bit curve. Currently,
 * this is the most efficient implementation out there, consuming ~8.8 million gas per call (~11.2 million after Fusaka).
 *
 * The approach is Strauss-Shamir double scalar multiplication with 6 bits of precompute + Jacobian coordinates.
 */
library ECDSA512 {
    using MemoryUtils for *;

    /**
     * @notice 512-bit curve parameters.
     */
    struct Parameters {
        bytes a;
        bytes b;
        bytes gx;
        bytes gy;
        bytes p;
        bytes n;
    }

    // solhint-disable-next-line contract-name-capwords
    struct _Parameters {
        uint512 a;
        uint512 b;
        uint512 gx;
        uint512 gy;
        uint512 p;
        uint512 n;
    }

    // solhint-disable-next-line contract-name-capwords
    struct _Inputs {
        uint512 r;
        uint512 s;
        uint512 x;
        uint512 y;
    }

    /**
     * @notice The function to verify the ECDSA signature
     * @param curveParams_ the 512-bit curve parameters.
     * @param hashedMessage_ the already hashed message to be verified.
     * @param signature_ the ECDSA signature. Equals to `bytes(r) + bytes(s)`.
     * @param pubKey_ the full public key of a signer. Equals to `bytes(x) + bytes(y)`.
     *
     * Note that signatures only from the lower part of the curve are accepted.
     * If your `s > n / 2`, change it to `s = n - s`.
     */
    function verify(
        Parameters memory curveParams_,
        bytes memory hashedMessage_,
        bytes memory signature_,
        bytes memory pubKey_
    ) internal view returns (bool) {
        unchecked {
            _Inputs memory inputs_;

            (inputs_.r, inputs_.s) = _u512FromBytes2(signature_);
            (inputs_.x, inputs_.y) = _u512FromBytes2(pubKey_);

            _Parameters memory params_ = _Parameters({
                a: U512.fromBytes(curveParams_.a),
                b: U512.fromBytes(curveParams_.b),
                gx: U512.fromBytes(curveParams_.gx),
                gy: U512.fromBytes(curveParams_.gy),
                p: U512.fromBytes(curveParams_.p),
                n: U512.fromBytes(curveParams_.n)
            });

            call512 call_ = U512.initCall();

            /// accept s only from the lower part of the curve
            if (
                U512.eqU256(inputs_.r, 0) ||
                U512.cmp(inputs_.r, params_.n) >= 0 ||
                U512.eqU256(inputs_.s, 0) ||
                U512.cmp(inputs_.s, U512.shr(params_.n, 1)) > 0
            ) {
                return false;
            }

            if (!_isOnCurve(call_, params_.p, params_.a, params_.b, inputs_.x, inputs_.y)) {
                return false;
            }

            uint512 scalar2_ = U512.modinv(call_, inputs_.s, params_.n);
            uint512 scalar1_ = U512.modmul(
                call_,
                U512.fromBytes(hashedMessage_),
                scalar2_,
                params_.n
            );
            U512.modmulAssign(call_, scalar2_, inputs_.r, params_.n);

            uint512[4] memory buffers_ = _allocateBuffers();
            uint512[3] memory point_;

            {
                /// We use 6-bit masks where the first 3 bits refer to `scalar1` and the last 3 bits refer to `scalar2`.
                uint512[3][64] memory points_ = _precomputePointsTable(
                    call_,
                    params_.p,
                    params_.a,
                    inputs_.x,
                    inputs_.y,
                    params_.gx,
                    params_.gy,
                    buffers_
                );

                point_ = _doubleScalarMultiplication(
                    call_,
                    params_.p,
                    params_.a,
                    points_,
                    scalar1_,
                    scalar2_,
                    buffers_
                );
            }

            return _xModNEqualsR(call_, params_, point_, inputs_.r, buffers_[0]);
        }
    }

    /**
     * @dev Check if a point in affine coordinates is on the curve.
     */
    function _isOnCurve(
        call512 call_,
        uint512 p_,
        uint512 a_,
        uint512 b_,
        uint512 x_,
        uint512 y_
    ) private view returns (bool) {
        unchecked {
            if (
                U512.eqU256(x_, 0) ||
                U512.cmp(x_, p_) >= 0 ||
                U512.eqU256(y_, 0) ||
                U512.cmp(y_, p_) >= 0
            ) {
                return false;
            }

            uint512 lhs_ = U512.modexpU256(call_, y_, 2, p_);
            uint512 rhs_ = U512.modexpU256(call_, x_, 3, p_);

            if (!U512.eqU256(a_, 0)) {
                rhs_ = U512.redadd(rhs_, U512.modmul(call_, x_, a_, p_), p_); // x^3 + a*x
            }

            if (!U512.eqU256(b_, 0)) {
                rhs_ = U512.redadd(rhs_, b_, p_); // x^3 + a*x + b
            }

            return U512.eq(lhs_, rhs_);
        }
    }

    /**
     * @dev Check if the affine x coordinate of a Jacobian point is congruent to `r` modulo `n`.
     * Compares `x * z^2` against `(r + k * n) * z^2` for every `r + k * n < p` to avoid the inversion.
     * Stops if `r + k * n` overflows 512 bits.
     */
    function _xModNEqualsR(
        call512 call_,
        _Parameters memory params_,
        uint512[3] memory point_,
        uint512 r_,
        uint512 buffer_
    ) private view returns (bool) {
        unchecked {
            if (U512.eqU256(point_[2], 0)) {
                return false;
            }

            uint512 zz_ = U512.modexpU256(call_, point_[2], 2, params_.p);
            uint512 candidate_ = U512.copy(r_);

            while (U512.cmp(candidate_, params_.p) < 0) {
                U512.modmulAssignTo(call_, candidate_, zz_, params_.p, buffer_);

                if (U512.eq(buffer_, point_[0])) {
                    return true;
                }

                U512.addAssign(candidate_, params_.n);

                if (U512.cmp(candidate_, params_.n) < 0) {
                    break;
                }
            }

            return false;
        }
    }

    /**
     * @dev Compute the Strauss-Shamir double scalar multiplication scalar1*G + scalar2*H.
     */
    function _doubleScalarMultiplication(
        call512 call_,
        uint512 p_,
        uint512 a_,
        uint512[3][64] memory points_,
        uint512 scalar1_,
        uint512 scalar2_,
        uint512[4] memory buffers_
    ) private view returns (uint512[3] memory point_) {
        unchecked {
            point_ = [U512.fromUint256(0), U512.fromUint256(0), U512.fromUint256(0)];

            uint256 mask_;
            uint256 mask1_;
            uint256 mask2_;

            for (uint256 bit = 3; bit <= 514;) {
                if (bit <= 512) {
                    mask1_ = _getWord(scalar1_, 512 - bit);
                    mask2_ = _getWord(scalar2_, 512 - bit);

                    if ((mask1_ >> 2) == 0 && (mask2_ >> 2) == 0) {
                        _twiceJacobian(call_, p_, a_, point_, buffers_);
                        ++bit;
                        continue;
                    }

                    _twiceJacobian(call_, p_, a_, point_, buffers_);
                    _twiceJacobian(call_, p_, a_, point_, buffers_);
                    _twiceJacobian(call_, p_, a_, point_, buffers_);

                    bit += 3;
                } else if (bit == 513) {
                    _twiceJacobian(call_, p_, a_, point_, buffers_);
                    _twiceJacobian(call_, p_, a_, point_, buffers_);

                    mask1_ = _getWord(scalar1_, 0) & 0x03;
                    mask2_ = _getWord(scalar2_, 0) & 0x03;

                    bit += 2;
                } else {
                    mask1_ = _getWord(scalar1_, 0) & 0x01;
                    mask2_ = _getWord(scalar2_, 0) & 0x01;

                    _twiceJacobian(call_, p_, a_, point_, buffers_);

                    ++bit;
                }

                mask_ = (mask1_ << 3) | mask2_;

                if (mask_ != 0) {
                    _addMixed(call_, p_, a_, point_, points_[mask_], buffers_);
                }
            }

            return point_;
        }
    }

    function _getWord(uint512 scalar_, uint256 bit_) private pure returns (uint256) {
        unchecked {
            uint256 word_;
            if (bit_ <= 253) {
                assembly {
                    word_ := mload(add(scalar_, 0x20))
                }

                return (word_ >> bit_) & 0x07;
            }

            if (bit_ <= 381) {
                assembly {
                    word_ := mload(add(scalar_, 0x10))
                }

                return (word_ >> (bit_ - 128)) & 0x07;
            }

            assembly {
                word_ := mload(scalar_)
            }

            return (word_ >> (bit_ - 256)) & 0x07;
        }
    }

    /**
     * @dev Double an elliptic curve point in Jacobian coordinates in place.
     * Uses the "dbl-1998-cmo-2" formulas with `z^4` computed by a single modexp.
     */
    function _twiceJacobian(
        call512 call_,
        uint512 p_,
        uint512 a_,
        uint512[3] memory point_,
        uint512[4] memory buffers_
    ) private view {
        unchecked {
            uint512 x_ = point_[0];
            uint512 y_ = point_[1];
            uint512 z_ = point_[2];

            if (U512.eqU256(z_, 0)) {
                return;
            }

            if (U512.eqU256(y_, 0)) {
                _setU256(z_, 0);
                return;
            }

            uint512 s_ = buffers_[0];
            uint512 m_ = buffers_[1];
            uint512 yyyy_ = buffers_[2];
            uint512 t_ = buffers_[3];

            U512.modexpU256AssignTo(call_, y_, 2, p_, t_);
            U512.modmulAssignTo(call_, x_, t_, p_, s_);
            U512.redaddAssign(s_, s_, p_);
            U512.redaddAssign(s_, s_, p_);

            U512.modexpU256AssignTo(call_, t_, 2, p_, yyyy_);
            U512.redaddAssign(yyyy_, yyyy_, p_);
            U512.redaddAssign(yyyy_, yyyy_, p_);
            U512.redaddAssign(yyyy_, yyyy_, p_);

            U512.modexpU256AssignTo(call_, x_, 2, p_, t_);
            U512.redaddAssignTo(t_, t_, p_, m_);
            U512.redaddAssign(m_, t_, p_);

            if (!U512.eqU256(a_, 0)) {
                U512.modexpU256AssignTo(call_, z_, 4, p_, t_);
                U512.modmulAssign(call_, t_, a_, p_);
                U512.redaddAssign(m_, t_, p_);
            }

            U512.modmulAssign(call_, z_, y_, p_);
            U512.redaddAssign(z_, z_, p_);

            U512.modexpU256AssignTo(call_, m_, 2, p_, x_);
            U512.redsubAssign(x_, s_, p_);
            U512.redsubAssign(x_, s_, p_);

            U512.redsubAssign(s_, x_, p_);
            U512.modmulAssignTo(call_, m_, s_, p_, y_);
            U512.redsubAssign(y_, yyyy_, p_);
        }
    }

    /**
     * @dev Add an affine point to an elliptic curve point in Jacobian coordinates in place.
     * Uses the "madd-2004-hmv" formulas with `z^3` and `h^3` computed by a single modexp.
     */
    function _addMixed(
        call512 call_,
        uint512 p_,
        uint512 a_,
        uint512[3] memory point_,
        uint512[3] memory affine_,
        uint512[4] memory buffers_
    ) private view {
        unchecked {
            if (U512.eqU256(affine_[2], 0)) {
                return;
            }

            uint512 x_ = point_[0];
            uint512 y_ = point_[1];
            uint512 z_ = point_[2];

            if (U512.eqU256(z_, 0)) {
                U512.assign(affine_[0], x_);
                U512.assign(affine_[1], y_);
                U512.assign(affine_[2], z_);
                return;
            }

            uint512 h_ = buffers_[0];
            uint512 r_ = buffers_[1];
            uint512 v_ = buffers_[2];

            U512.modexpU256AssignTo(call_, z_, 2, p_, h_);
            U512.modexpU256AssignTo(call_, z_, 3, p_, r_);
            U512.modmulAssign(call_, h_, affine_[0], p_);
            U512.modmulAssign(call_, r_, affine_[1], p_);
            U512.redsubAssign(h_, x_, p_);
            U512.redsubAssign(r_, y_, p_);

            if (U512.eqU256(h_, 0)) {
                if (U512.eqU256(r_, 0)) {
                    _twiceJacobian(call_, p_, a_, point_, buffers_);
                } else {
                    _setU256(z_, 0);
                }

                return;
            }

            U512.modmulAssign(call_, z_, h_, p_);

            U512.modexpU256AssignTo(call_, h_, 2, p_, v_);
            U512.modexpU256Assign(call_, h_, 3, p_);
            U512.modmulAssign(call_, v_, x_, p_);

            U512.modexpU256AssignTo(call_, r_, 2, p_, x_);
            U512.redsubAssign(x_, h_, p_);
            U512.redsubAssign(x_, v_, p_);
            U512.redsubAssign(x_, v_, p_);

            U512.redsubAssign(v_, x_, p_);
            U512.modmulAssign(call_, v_, r_, p_);
            U512.modmulAssign(call_, h_, y_, p_);
            U512.redsubAssignTo(v_, h_, p_, y_);
        }
    }

    function _precomputePointsTable(
        call512 call_,
        uint512 p_,
        uint512 a_,
        uint512 hx_,
        uint512 hy_,
        uint512 gx_,
        uint512 gy_,
        uint512[4] memory buffers_
    ) private view returns (uint512[3][64] memory points_) {
        unchecked {
            uint512[3] memory h_ = [hx_, hy_, U512.fromUint256(1)];
            uint512[3] memory g_ = [gx_, gy_, U512.fromUint256(1)];

            points_[0x01] = _copyPoint(h_);
            points_[0x08] = _copyPoint(g_);

            for (uint256 i = 0; i < 8; ++i) {
                for (uint256 j = 0; j < 8; ++j) {
                    if (i + j < 2) {
                        continue;
                    }

                    uint256 maskTo = (i << 3) | j;

                    if (i != 0) {
                        points_[maskTo] = _copyPoint(points_[((i - 1) << 3) | j]);
                        _addMixed(call_, p_, a_, points_[maskTo], g_, buffers_);
                    } else {
                        points_[maskTo] = _copyPoint(points_[j - 1]);
                        _addMixed(call_, p_, a_, points_[maskTo], h_, buffers_);
                    }
                }
            }

            _normalizePointsTable(call_, p_, points_, buffers_[0]);

            return points_;
        }
    }

    /**
     * @dev Convert the Jacobian points to affine coordinates using a single batched inversion.
     */
    function _normalizePointsTable(
        call512 call_,
        uint512 p_,
        uint512[3][64] memory points_,
        uint512 buffer_
    ) private view {
        unchecked {
            uint512[64] memory inverses_;
            uint512 inverse_ = U512.fromUint256(1);

            for (uint256 i = 1; i < 64; ++i) {
                uint512 z_ = points_[i][2];

                if (U512.eqU256(z_, 0) || U512.eqU256(z_, 1)) {
                    continue;
                }

                inverses_[i] = U512.copy(inverse_);
                U512.modmulAssign(call_, inverse_, z_, p_);
            }

            U512.modinvAssign(call_, inverse_, p_);

            for (uint256 i = 63; i > 0; --i) {
                uint512[3] memory point_ = points_[i];

                if (U512.eqU256(point_[2], 0) || U512.eqU256(point_[2], 1)) {
                    continue;
                }

                uint512 zInv_ = inverses_[i];

                U512.modmulAssign(call_, zInv_, inverse_, p_);
                U512.modmulAssign(call_, inverse_, point_[2], p_);

                U512.modexpU256AssignTo(call_, zInv_, 2, p_, buffer_);
                U512.modmulAssign(call_, point_[0], buffer_, p_);
                U512.modexpU256AssignTo(call_, zInv_, 3, p_, buffer_);
                U512.modmulAssign(call_, point_[1], buffer_, p_);

                _setU256(point_[2], 1);
            }
        }
    }

    function _copyPoint(uint512[3] memory point_) private pure returns (uint512[3] memory) {
        return [U512.copy(point_[0]), U512.copy(point_[1]), U512.copy(point_[2])];
    }

    function _allocateBuffers() private pure returns (uint512[4] memory buffers_) {
        for (uint256 i = 0; i < 4; ++i) {
            buffers_[i] = U512.fromUint256(0);
        }
    }

    function _setU256(uint512 u512_, uint256 u256_) private pure {
        assembly {
            mstore(u512_, 0x00)
            mstore(add(u512_, 0x20), u256_)
        }
    }

    /**
     * @dev Convert 128 bytes to two 512-bit unsigned integers.
     */
    function _u512FromBytes2(bytes memory bytes_) private view returns (uint512, uint512) {
        unchecked {
            assert(bytes_.length == 128);

            bytes memory lhs_ = new bytes(64);
            bytes memory rhs_ = new bytes(64);

            MemoryUtils.unsafeCopy(bytes_.getDataPointer(), lhs_.getDataPointer(), 64);
            MemoryUtils.unsafeCopy(bytes_.getDataPointer() + 64, rhs_.getDataPointer(), 64);

            return (U512.fromBytes(lhs_), U512.fromBytes(rhs_));
        }
    }
}
