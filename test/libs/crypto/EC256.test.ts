import { expect } from "chai";
import hre from "hardhat";

import { Reverter } from "@test-helpers";

import type { EC256Mock } from "@ethers-v6";

import { secp256k1 } from "@noble/curves/secp256k1.js";

const { ethers, networkHelpers } = await hre.network.connect();

describe("EC256", () => {
  const reverter: Reverter = new Reverter(networkHelpers);

  let ec256: EC256Mock;

  before("setup", async () => {
    const EC256Mock = await ethers.getContractFactory("EC256Mock");

    ec256 = await EC256Mock.deploy();

    await reverter.snapshot();
  });

  afterEach(reverter.revert);

  describe("toAffine", () => {
    it("should return zero affine", async () => {
      expect(await ec256.affineInfinity()).to.deep.equal([0, 0]);
    });
  });

  describe("basepoint", () => {
    it("should return correct basepoint", async () => {
      const secp256k1 = await ec256.secp256k1CurveParams();

      expect(await ec256.basepoint()).to.deep.equal([secp256k1.gx, secp256k1.gy]);
    });
  });

  describe("negatePoint", () => {
    it("should negate point correctly", async () => {
      const p = secp256k1.Point.BASE.multiply(123n);

      expect(await ec256.negatePoint(p.toAffine())).to.be.deep.equal([p.x, secp256k1.Point.CURVE().p - p.y]);
      expect(await ec256.negatePoint({ x: 15, y: 0 })).to.be.deep.equal([15, 0]);
    });
  });

  describe("jacobian", () => {
    const g = { x: secp256k1.Point.BASE.x, y: secp256k1.Point.BASE.y, z: 1n };
    const infinity = { x: 0n, y: 0n, z: 0n };

    it("should handle the point at infinity", async () => {
      expect(await ec256.jAddPoint(infinity, g)).to.deep.equal([g.x, g.y, g.z]);
      expect(await ec256.jAddPoint(g, infinity)).to.deep.equal([g.x, g.y, g.z]);
      expect(await ec256.jDoublePoint(infinity)).to.deep.equal([0n, 0n, 0n]);
      expect(await ec256.jEqual(infinity, g)).to.be.false;
    });

    it("should multiply point correctly", async () => {
      const p = secp256k1.Point.BASE.multiply(123n);

      expect(await ec256.multShamir(secp256k1.Point.BASE.toAffine(), 123n)).to.deep.equal([p.x, p.y]);
    });
  });

  describe("subPoint", () => {
    it("should subtract point correctly", async () => {
      const p1 = secp256k1.Point.BASE.multiply(123n);
      const p2 = secp256k1.Point.BASE.multiply(122n);
      const p3 = p1.add(p2);

      expect(await ec256.subPoint(p1, secp256k1.Point.BASE.toAffine())).to.be.deep.equal([p2.x, p2.y]);
      expect(await ec256.subPoint(p3.toAffine(), p2.toAffine())).to.be.deep.equal([p1.x, p1.y]);
    });
  });
});
