// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import { describe, expect, it } from "vitest";
import { dragOffset, liftVelocity, outside, releaseCloses, releaseVelocity } from "./sheet";

describe("releaseCloses", () => {
  it("closes a sheet pulled a third of the way down, or 160 points on a tall one", () => {
    expect(releaseCloses(99, 300, 0)).toBe(false);
    expect(releaseCloses(100, 300, 0)).toBe(true);
    expect(releaseCloses(159, 700, 0)).toBe(false);
    expect(releaseCloses(160, 700, 0)).toBe(true);
  });

  it("closes on a flick down however short the pull", () => {
    expect(releaseCloses(12, 600, 0.6)).toBe(true);
  });

  it("stays when flicked back up, or not pulled down at all", () => {
    expect(releaseCloses(200, 600, -0.4)).toBe(false);
    expect(releaseCloses(0, 600, 2)).toBe(false);
    expect(releaseCloses(-10, 600, 2)).toBe(false);
  });
});

describe("dragOffset", () => {
  it("follows the finger down", () => {
    expect(dragOffset(0)).toBe(0);
    expect(dragOffset(120)).toBe(120);
  });

  it("gives a little when pulled up, less the further, never past 24 points", () => {
    expect(dragOffset(-4)).toBeCloseTo(-6);
    expect(dragOffset(-16)).toBeCloseTo(-12);
    expect(dragOffset(-400)).toBe(-24);
  });
});

describe("releaseVelocity", () => {
  it("measures the last 80 milliseconds of the drag", () => {
    const samples: [number, number][] = [
      [0, 100],
      [100, 100],
      [140, 120],
      [180, 160],
    ];
    expect(releaseVelocity(samples)).toBeCloseTo(60 / 80);
  });

  it("is still for a single touch or none", () => {
    expect(releaseVelocity([])).toBe(0);
    expect(releaseVelocity([[10, 40]])).toBe(0);
  });
});

describe("liftVelocity", () => {
  // A short flick at 0.55 points per millisecond, just over the flick speed.
  const moves: [number, number][] = [
    [0, 100],
    [16, 108.8],
    [32, 117.6],
  ];

  it("is the last moves' speed for a finger that leaves as it moves, touchend a little late or not", () => {
    expect(liftVelocity(moves, 32)).toBeCloseTo(0.55);
    expect(liftVelocity(moves, 48)).toBeCloseTo(0.55);
    expect(releaseCloses(17.6, 600, liftVelocity(moves, 48))).toBe(true);
  });

  it("is still for a finger that rested before leaving, so a short pull stays", () => {
    expect(liftVelocity(moves, 83)).toBe(0);
    expect(liftVelocity(moves, 532)).toBe(0);
    expect(releaseCloses(17.6, 600, liftVelocity(moves, 532))).toBe(false);
  });

  it("is still without moves", () => {
    expect(liftVelocity([], 10)).toBe(0);
  });

  it("counts a finger that moved on before touchend, as a last move", () => {
    // One touchmove (which starts the pull), then 15 points more by touchend 12 ms later.
    expect(liftVelocity([[0, 110]], 12, 125)).toBeCloseTo(1.25);
    expect(releaseCloses(25, 600, liftVelocity([[0, 110]], 12, 125))).toBe(true);
    // Lifted where the last move left it: the moves' own speed, not slowed by the wait.
    expect(liftVelocity(moves, 48, 117.6)).toBeCloseTo(0.55);
    // Moved on, but after resting: still.
    expect(liftVelocity([[0, 110]], 80, 125)).toBe(0);
  });
});

describe("outside", () => {
  const sheet = { left: 0, top: 400, right: 390, bottom: 844 };

  it("is the dimmed page above a sheet", () => {
    expect(outside(sheet, 200, 120)).toBe(true);
  });

  it("is not the sheet's own padding or edge", () => {
    expect(outside(sheet, 5, 405)).toBe(false);
    expect(outside(sheet, 390, 400)).toBe(false);
  });
});
