// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import { describe, expect, it } from "vitest";
import { dragOffset, outside, releaseCloses, releaseVelocity } from "./sheet";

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

  it("is still for a fast short pull held before letting go, so the sheet stays", () => {
    const moves: [number, number][] = [
      [0, 100],
      [16, 120],
      [32, 140],
    ];
    // Let go 10 ms after the last move: a flick, which closes.
    expect(releaseVelocity([...moves, [42, 140]])).toBeGreaterThanOrEqual(0.5);
    expect(releaseCloses(40, 600, releaseVelocity([...moves, [42, 140]]))).toBe(true);
    // Let go half a second later, the finger where it was: no flick, and too short to close.
    expect(releaseVelocity([...moves, [532, 140]])).toBe(0);
    expect(releaseCloses(40, 600, releaseVelocity([...moves, [532, 140]]))).toBe(false);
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
