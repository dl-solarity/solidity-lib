# Changelog

## [patch]

- Fixed `ED256` `pEqual` treating the all-zero point as equal to every point.
- Fixed `pMultShamir` and `pMultShamir2` returning the all-zero point instead of infinity.

## [3.4.1]

- Fixed `U512` `modadd` dropping the sum overflow bit.

## [3.4.0]

- Updated dependencies: OpenZeppelin `5.6.1`, solady `0.1.27`, Hardhat `3.24.0`.
- Added EIP-7951 P-256 precompile support to `ECDSA256`.
- Added ERC-1271 `isValidSignature` to `ARecoverableAccount` for the EIP-7702 account key signatures.
- Added EIP-2535 compatible `address(0)` facet support to `Diamond` remove action.
- Added names and implementations length check to `APoolContractsRegistry` `_setNewImplementations`.
- Switched bridge handlers operation hashes from `abi.encodePacked` to `abi.encode`.
- Hardened `ABridge` by enforcing unique signer top bytes on addition, checking handlers length on init, and rejecting value in `ERC20Handler` and `MessageHandler` dispatches.
- Made `AdminableProxyUpgrader` `upgrade` payable to forward value to the initialization call.
- Fixed `AMerkleWhitelisted` second preimage attack by double hashing `onlyWhitelisted` leaves.
- Fixed `RSASSAPSS` modulus bit length calculation and added signature range check.
- Fixed `TxMerkleProof` transaction index malleability.
- Fixed `RecoverableAccount` revert on malformed signatures.
- Fixed `CartesianMerkleTree` forged exclusion proofs by adding `nonExistenceChild` to the `Proof` struct.
- Fixed `SparseMerkleTree` `processProof` accepting exclusion proofs of existing keys and `getNodeByKey` excessive gas usage.
- Fixed `IncrementalMerkleTree` proof verification accepting inner nodes by hashing the element internally and capped `setHeight` at 256.
- Fixed `IndexedMerkleTree` `update` breaking the leaves order when the low leaf is unchanged.
- Fixed `IndexedMerkleTree` exclusion proofs verification by committing the next leaf value. Switched leaf hashing from `hash4` to `hash5`.
- Fixed `Vector` memory corruption on oversized `new` lengths.
- Fixed `ARBACGroupable` explicit default group membership bypassing `toggleDefaultGroup` and `ARBAC` registering resources without permissions.
- Fixed `MemoryUtils` `unsafeCopy` silently ignoring the identity precompile failure.
- Removed unused `IERC721Crosschain` and `IERC1155Crosschain` interfaces.
- Fixed `TxParser` `isTransaction` reverting on malformed data and added version 3 (TRUC) transactions support.
- Fixed `Diamond` accepting facets and init contracts without code.
- Optimized `ECDSA384` and `ECDSA512` for Fusaka by switching to Jacobian coordinates.
- Optimized `Schnorr256` verification with a single Strauss-Shamir multiplication.
- Optimized `EC256` `jEqual` and `ED256` `pEqual` by removing modular inversions.
- Optimized `EC256` and `ED256` Shamir multiplications by accumulating the result in place.

## [3.3.3]

- Added `IndexedMerkleTree` library that implements Indexed Merkle Tree data structure.

## [3.3.2]

- Fixed `RecoverableAccount` execution gas estimation revert.

## [3.3.1]

- Fixed `viaIR` compilation.
- Migrated to OIDC npm publishing.

## [3.3.0]

- Fixed two critical, three high, four low, and two info issues found during the library audit.
- Migrated from solhint to slippy.

## [3.2.8]

- Added `ED256` library for 256-bit Twisted Edwards curve arithmetic.
- Optimized `U512` library `eq(mload(a_), 0)` -> `iszero(mload(a_))`.

## [3.2.7]

- Added `extract` function to the `Schnorr256` library to extract a secret from a standard/adaptor Schnorr signature pair.

## [3.2.6]

- Enhanced the `ABridge` contract architecture.
  - Adding modular handler contracts for assets and messages management.
  - Added `Batcher` contract for batched execution during redemption.
  - Added arbitrary messages handler.
  - Removed ERC721 and ERC1155 handlers.
- Fixed encoding of locktime in `TxParser` library.
- Clarified CI sequence.

## [3.2.5]

- Separated txid and wtxid calculations in `TxParser` library.

## [3.2.4]

- Added `ARecoverableAccount` contract, an all-in-one EIP-7702/ERC-4337 account with ERC-7821 batching, ERC-4337 gas sponsorship, and ERC-7947 recovery.
- Added eslint.

## [3.2.3]

- Slightly extended Merkle Trees functionality. Added `processProof` function.

## [3.2.2]

- Migrated to Hardhat 3.

## [3.2.1]

- Added `Bridge v0.1` contracts for simple cross-chain token transfers. AMB + modules will be added in the subsequent releases.
- Added `verifyProof` function to the `CartesianMerkleTree` and the `IncrementalMerkleTree` libraries.
- Removed `CompoundRateKeeper` contract in favor of PRBMath library.
- Fixed `pre-release` GitHub CI workflow.

## [3.2.0]

Added several new libs to work with Bitcoin:

- `BlockHeader` to parse and format Bitcoin block headers.
- `TxMerkleProof` to verify the inclusion of a Bitcoin transaction in a block.
- `TxParser` to parse and format Bitcoin transactions.
- `EndianConverter` to convert between little-endian and big-endian formats.

Removed rarely used, legacy libs and contracts:

- `SetHelper`.
- `UniswapV2Oracle`.
- `UniswapV3Oracle`.
