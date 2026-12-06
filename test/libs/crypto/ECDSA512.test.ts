import { expect } from "chai";
import hre from "hardhat";

import { Reverter } from "@test-helpers";

import type { ECDSA512Mock } from "@ethers-v6";

import { invert } from "@noble/curves/abstract/modular.js";
import { weierstrass } from "@noble/curves/abstract/weierstrass.js";

const { ethers, networkHelpers } = await hre.network.connect();

describe("ECDSA512", () => {
  const reverter: Reverter = new Reverter(networkHelpers);

  let ecdsa512: ECDSA512Mock;

  before("setup", async () => {
    const ECDSA512Mock = await ethers.getContractFactory("ECDSA512Mock");

    ecdsa512 = await ECDSA512Mock.deploy();

    await reverter.snapshot();
  });

  afterEach(reverter.revert);

  describe("brainpoolP512r1", () => {
    const point = weierstrass({
      p: 0xaadd9db8dbe9c48b3fd4e6ae33c9fc07cb308db3b3c9d20ed6639cca703308717d4d9b009bc66842aecda12ae6a380e62881ff2f2d82c68528aa6056583a48f3n,
      n: 0xaadd9db8dbe9c48b3fd4e6ae33c9fc07cb308db3b3c9d20ed6639cca70330870553e5c414ca92619418661197fac10471db1d381085ddaddb58796829ca90069n,
      h: 1n,
      a: 0x7830a3318b603b89e2327145ac234cc594cbdd8d3df91610a83441caea9863bc2ded5d5aa8253aa10a2ef1c98b9ac8b57f1117a72bf2c7b9e7c1ac4d77fc94can,
      b: 0x3df91610a83441caea9863bc2ded5d5aa8253aa10a2ef1c98b9ac8b57f1117a72bf2c7b9e7c1ac4d77fc94cadc083e67984050b75ebae5dd2809bd638016f723n,
      Gx: 0x81aee4bdd82ed9645a21322e9c4c6a9385ed9f70b5d916c1b43b62eef4d0098eff3b1f78e2d0d48d50d1687b93b97d5f7c6d5047406a5e688b352209bcb9f822n,
      Gy: 0x7dde385d566332ecc0eabfa9cf7822fdf209f70024a57b1aa000c55b881f8111b2dcde494a5f485e5bca4bd88a2763aed1ca2b2fa8f0540678cd1e0f3ad80892n,
    });

    const signature =
      "0x0bd2593447cc6c02caf99d60418dd42e9a194c910e6755ed0c7059acac656b04ccfe1e8348462ee43066823aee2fed7ca012e9890dfb69866d7ae88b6506f9c744b42304e693796618d090dbcb2a2551c3cb78534611e61fd9d1a5c0938b5b8ec6ed53d2d28999eabbd8e7792d167fcf582492403a6a0f7cc94c73a28fb76b71";
    const pubKey =
      "0x67cea1bedf84cbdcba69a05bb2ce3a2d1c9d911d236c480929a16ad697b45a6ca127079fe8d7868671e28ef33bdf9319e2e51c84b190ac5c91b51baf0a980ba500a7e79006194b5378f65cbe625ef2c47c64e56040d873b995b5b1ebaa4a6ce971da164391ff619af3bcfc71c5e1ad27ee0e859c2943e2de8ef7c43d3c976e9b";
    const message =
      "0x43f800fbeaf9238c58af795bcdad04bc49cd850c394d3382953356b023210281757b30e19218a37cbd612086fbc158caa8b4e1acb2ec00837e5d941f342fb3cc";

    it("should verify the signature", async () => {
      expect(await ecdsa512.verifyBrainpoolP512r1WithoutHashing(message, signature, pubKey)).to.be.true;
    });

    it("should not verify invalid signature", async () => {
      expect(await ecdsa512.verifyBrainpoolP512r1WithoutHashing(ethers.toBeHex(1n, 64), signature, pubKey)).to.be.false;
    });

    it("should not verify invalid r or public key", async () => {
      const zeroR = ethers.concat([ethers.toBeHex(0n, 64), ethers.toBeHex(1n, 64)]);

      expect(await ecdsa512.verifyBrainpoolP512r1WithoutHashing(message, zeroR, pubKey)).to.be.false;
      expect(await ecdsa512.verifyBrainpoolP512r1WithoutHashing(message, signature, ethers.toBeHex(0n, 128))).to.be
        .false;
    });

    it("should not verify if the result is the point at infinity", async () => {
      const { p, Gx, Gy } = point.CURVE();

      expect(
        await ecdsa512.verifyBrainpoolP512r1WithoutHashing(
          ethers.toBeHex(1n, 64),
          ethers.concat([ethers.toBeHex(1n, 64), ethers.toBeHex(1n, 64)]),
          ethers.concat([ethers.toBeHex(Gx, 64), ethers.toBeHex(p - Gy, 64)]),
        ),
      ).to.be.false;
    });

    it("should not verify if r + n overflows", async () => {
      const { n } = point.CURVE();

      expect(
        await ecdsa512.verifyBrainpoolP512r1WithoutHashing(
          message,
          ethers.concat([ethers.toBeHex(n - 1n, 64), ethers.toBeHex(1n, 64)]),
          pubKey,
        ),
      ).to.be.false;
    });

    it("should verify the signature if the public key is G or -G", async () => {
      const n = point.CURVE().n;

      const nonce = 2n;
      const r = point.BASE.multiply(nonce).toAffine().x % n;

      for (const privateKey of [1n, n - 1n]) {
        let s = (invert(nonce, n) * (1n + r * privateKey)) % n;
        s = s > n / 2n ? n - s : s;

        const pubKey = point.BASE.multiply(privateKey).toAffine();

        expect(
          await ecdsa512.verifyBrainpoolP512r1WithoutHashing(
            ethers.toBeHex(1n, 64),
            ethers.concat([ethers.toBeHex(r, 64), ethers.toBeHex(s, 64)]),
            ethers.concat([ethers.toBeHex(pubKey.x, 64), ethers.toBeHex(pubKey.y, 64)]),
          ),
        ).to.be.true;
      }
    });
  });
});
