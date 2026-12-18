import { expect } from "chai";
import hre from "hardhat";

import { Reverter } from "@test-helpers";

import type { ED256Mock } from "@ethers-v6";

import type { Point } from "@zk-kit/baby-jubjub";
import { Base8, addPoint, mulPointEscalar } from "@zk-kit/baby-jubjub";

const { ethers, networkHelpers } = await hre.network.connect();

describe("ED256", () => {
  const reverter: Reverter = new Reverter(networkHelpers);

  const p: Point<bigint> = [
    17777552123799933955779906779655732241715742912184938656739573121738514868268n,
    2626589144620713026669568689430873010625803728049924121243784502389097019475n,
  ];

  let babyJubJub: ED256Mock;

  before("setup", async () => {
    const ED256Mock = await ethers.getContractFactory("ED256Mock");

    babyJubJub = await ED256Mock.deploy();

    await reverter.snapshot();
  });

  afterEach(reverter.revert);

  describe("basepoint", () => {
    it("should return correct basepoint", async () => {
      expect(await babyJubJub.basepoint()).to.deep.equal(Base8);
      expect(await babyJubJub.pBasepoint()).to.deep.equal([Base8[0], Base8[1], 1]);

      const curveParams = await babyJubJub.babyJubJub();
      expect(await babyJubJub.equal({ x: curveParams.gx, y: curveParams.gy }, { x: Base8[0], y: Base8[1] })).to.be.true;
    });
  });

  describe("toScalar", () => {
    it("should return correct scalar", async () => {
      const curveParams = await babyJubJub.babyJubJub();

      const invalidScalar = curveParams.n + 5n;
      const validScalar = curveParams.n - 5n;

      expect(await babyJubJub.toScalar(invalidScalar)).to.be.equal(5n);

      expect(await babyJubJub.isValidScalar(invalidScalar)).to.be.false;
      expect(await babyJubJub.isValidScalar(validScalar)).to.be.true;
    });
  });

  describe("isOnCurve & infinity", () => {
    it("should check whether the point is on curve correctly", async () => {
      expect(await babyJubJub.isOnCurve({ x: p[0], y: p[1] })).to.be.true;
      expect(await babyJubJub.isOnCurve({ x: 0, y: 1 })).to.be.true;
      expect(await babyJubJub.isOnCurve({ x: p[0], y: p[1] + 2n })).to.be.false;
      expect(await babyJubJub.isOnCurve({ x: 0, y: 0 })).to.be.false;
    });

    it("should return infinity point correctly", async () => {
      const projectiveInfinity1 = { x: 0, y: 1, z: 1 };
      const projectiveInfinity2 = { x: 0, y: 6, z: 6 };

      const invalidProjectiveInfinity1 = { x: 0, y: 2, z: 6 };
      const invalidProjectiveInfinity2 = { x: 1, y: 1, z: 1 };

      expect(await babyJubJub.pInfinity()).to.be.deep.equal(Object.values(projectiveInfinity1));
      expect(await babyJubJub.affineInfinity()).to.be.deep.equal([0, 1]);

      expect(await babyJubJub.isProjectiveInfinity(projectiveInfinity1)).to.be.true;
      expect(await babyJubJub.isProjectiveInfinity(projectiveInfinity2)).to.be.true;
      expect(await babyJubJub.isProjectiveInfinity(invalidProjectiveInfinity1)).to.be.false;
      expect(await babyJubJub.isProjectiveInfinity(invalidProjectiveInfinity2)).to.be.false;
    });

    it("should compare infinity points correctly", async () => {
      const zero = { x: 0, y: 0, z: 0 };
      const base = { x: Base8[0], y: Base8[1], z: 1 };

      expect(await babyJubJub.pEqual(zero, base)).to.be.false;
      expect(await babyJubJub.pEqual(base, zero)).to.be.false;
      expect(await babyJubJub.pEqual({ x: 0, y: 1, z: 1 }, { x: 0, y: 6, z: 6 })).to.be.true;
    });
  });

  describe("negatePoint", () => {
    it("should negate point correctly", async () => {
      const curveParams = await babyJubJub.babyJubJub();

      expect(await babyJubJub.negatePoint({ x: p[0], y: p[1] })).to.be.deep.equal([curveParams.p - p[0], p[1]]);
      expect(await babyJubJub.negatePoint({ x: 0, y: 15 })).to.be.deep.equal([0, 15]);
    });
  });

  describe("addPoint", () => {
    it("should add two points correctly", async () => {
      expect(await babyJubJub.addPoint({ x: p[0], y: p[1] }, { x: Base8[0], y: Base8[1] })).to.be.deep.equal(
        addPoint(p, Base8),
      );
      expect(await babyJubJub.addPoint({ x: Base8[0], y: Base8[1] }, { x: p[0], y: p[1] })).to.be.deep.equal(
        addPoint(p, Base8),
      );
      expect(await babyJubJub.addPoint({ x: p[0], y: p[1] }, { x: p[0], y: p[1] })).to.be.deep.equal(addPoint(p, p));
      expect(await babyJubJub.addPoint({ x: Base8[0], y: Base8[1] }, { x: Base8[0], y: Base8[1] })).to.be.deep.equal(
        addPoint(Base8, Base8),
      );
      expect(await babyJubJub.addPoint({ x: p[0], y: p[1] }, { x: 0, y: 1 })).to.be.deep.equal(p);
      expect(await babyJubJub.addPoint({ x: 0, y: 1 }, { x: Base8[0], y: Base8[1] })).to.be.deep.equal(Base8);
    });
  });

  describe("subPoint", () => {
    it("should subtract points correctly", async () => {
      const p2 = addPoint(p, Base8);
      const p3 = addPoint(p2, p);

      expect(await babyJubJub.subPoint({ x: p2[0], y: p2[1] }, { x: p[0], y: p[1] })).to.be.deep.equal(Base8);
      expect(await babyJubJub.subPoint({ x: p3[0], y: p3[1] }, { x: p[0], y: p[1] })).to.be.deep.equal(
        addPoint(p, Base8),
      );
    });
  });

  describe("double", () => {
    it("should double a point correctly", async () => {
      expect(await babyJubJub.doublePoint({ x: p[0], y: p[1] })).to.be.deep.equal(addPoint(p, p));
      expect(await babyJubJub.doublePoint({ x: Base8[0], y: Base8[1] })).to.be.deep.equal(addPoint(Base8, Base8));
      expect(await babyJubJub.doublePoint({ x: 0, y: 1 })).to.be.deep.equal([0, 1]);
    });
  });

  describe("multShamir", () => {
    it("should multiply a point by scalar correctly", async () => {
      expect(await babyJubJub.multShamir({ x: p[0], y: p[1] }, 15)).to.be.deep.equal(mulPointEscalar(p, 15n));
      expect(await babyJubJub.multShamir({ x: p[0], y: p[1] }, p[0])).to.be.deep.equal(mulPointEscalar(p, p[0]));
    });

    it("should return non-zero infinity point", async () => {
      const curveParams = await babyJubJub.babyJubJub();

      const results = [
        await babyJubJub.pMultShamir({ x: Base8[0], y: Base8[1] }, 0),
        await babyJubJub.pMultShamir({ x: 0, y: 1 }, 5),
        await babyJubJub.pMultShamir({ x: 0, y: curveParams.p - 1n }, 2),
      ];

      for (const result of results) {
        expect(await babyJubJub.isProjectiveInfinity({ x: result.x, y: result.y, z: result.z })).to.be.true;
        expect(result.z).to.not.equal(0n);
      }
    });
  });

  describe("multShamir2", () => {
    it("should multiply two points by scalars and add them correctly", async () => {
      const p2 = addPoint(Base8, p);

      expect(
        await babyJubJub.multShamir2({ x: Base8[0], y: Base8[1] }, { x: p[0], y: p[1] }, p[0], p[1]),
      ).to.be.deep.equal(addPoint(mulPointEscalar(Base8, p[0]), mulPointEscalar(p, p[1])));

      const p3 = await babyJubJub.multShamir2({ x: p[0], y: p[1] }, { x: p2[0], y: p2[1] }, 10, 437828);
      const p4 = addPoint(mulPointEscalar(p, 10n), mulPointEscalar(p2, 437828n));
      const p5 = addPoint(mulPointEscalar(p, 437828n), mulPointEscalar(p2, 10n));

      expect(p3).to.be.deep.equal(p4);
      expect(await babyJubJub.equal({ x: p4[0], y: p4[1] }, { x: p5[0], y: p5[1] })).to.be.false;
    });

    it("should return non-zero infinity point", async () => {
      const results = [
        await babyJubJub.pMultShamir2({ x: Base8[0], y: Base8[1] }, { x: p[0], y: p[1] }, 0, 0),
        await babyJubJub.pMultShamir2({ x: 0, y: 1 }, { x: 0, y: 1 }, 3, 5),
      ];

      for (const result of results) {
        expect(await babyJubJub.isProjectiveInfinity({ x: result.x, y: result.y, z: result.z })).to.be.true;
        expect(result.z).to.not.equal(0n);
      }
    });
  });
});
