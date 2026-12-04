// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import { describe, expect, it } from "vitest";
import { typeScale } from "./type";

describe("typeScale", () => {
  it("is 1 at the standard text size", () => {
    expect(typeScale(17)).toBe(1);
  });

  it("follows the larger and smaller sizes", () => {
    expect(typeScale(21)).toBe(1.235);
    expect(typeScale(15)).toBe(0.882);
  });

  it("stops at the smallest size and at twice the standard", () => {
    expect(typeScale(12)).toBe(0.824);
    expect(typeScale(53)).toBe(2);
  });

  it("stays standard when the size can't be read", () => {
    expect(typeScale(Number.NaN)).toBe(1);
    expect(typeScale(0)).toBe(1);
  });
});
