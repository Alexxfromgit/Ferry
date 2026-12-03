// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// Tests for how phones' page scrolling is read (page.svelte.ts).
import { beforeEach, describe, expect, it } from "vitest";
import { onPageScroll, page, resetPageScroll } from "./page.svelte";

beforeEach(() => resetPageScroll());

describe("page scroll", () => {
  it("folds on the way down and unfolds on the way back up", () => {
    onPageScroll(100, 1000);
    expect(page).toMatchObject({ scrolled: true, collapsed: true, extended: false });
    onPageScroll(60, 1000);
    expect(page.extended).toBe(true);
  });

  it("ignores iOS's bounce at the bottom", () => {
    onPageScroll(500, 600);
    onPageScroll(640, 600); // overshoots the end…
    onPageScroll(600, 600); // …and springs back
    expect(page.extended).toBe(false);
  });

  it("ignores the bounce above the top", () => {
    onPageScroll(-40, 600);
    expect(page).toMatchObject({ scrolled: false, collapsed: false, extended: true });
  });
});
