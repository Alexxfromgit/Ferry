// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// Tests for Android's Back inside Ferry (back.svelte.ts).
import { afterEach, describe, expect, it, vi } from "vitest";
import { canGoBack, endPreview, goBack, onBack, previewBack, resetBack } from "./back.svelte";

afterEach(() => resetBack());

describe("back stack", () => {
  it("has nothing to go back from at first", () => {
    expect(canGoBack()).toBe(false);
    expect(goBack()).toBe(false);
  });

  it("closes the latest thing opened first", () => {
    const order: string[] = [];
    onBack(() => order.push("tab"));
    onBack(() => order.push("preview"));
    expect(canGoBack()).toBe(true);
    expect(goBack()).toBe(true);
    expect(goBack()).toBe(true);
    expect(order).toEqual(["preview", "tab"]);
    expect(canGoBack()).toBe(false);
  });

  it("forgets what closed another way", () => {
    const close = vi.fn();
    const remove = onBack(close);
    remove();
    expect(canGoBack()).toBe(false);
    expect(goBack()).toBe(false);
    expect(close).not.toHaveBeenCalled();
  });

  it("removing twice, or after Back closed it, is harmless", () => {
    const first = vi.fn();
    const second = vi.fn();
    onBack(first);
    const removeSecond = onBack(second);
    goBack();
    removeSecond();
    removeSecond();
    expect(canGoBack()).toBe(true);
    goBack();
    expect(first).toHaveBeenCalledOnce();
    expect(second).toHaveBeenCalledOnce();
  });

  it("the gesture moves what's about to close, and letting go puts it back", () => {
    const el = { dataset: {} as Record<string, string>, style: new Map<string, string>() };
    const target = {
      dataset: el.dataset,
      style: {
        setProperty: (k: string, v: string) => el.style.set(k, v),
        removeProperty: (k: string) => el.style.delete(k),
      },
    } as unknown as HTMLElement;
    onBack(() => {}, () => target);

    previewBack(0.4, -1);
    expect(el.dataset.backTarget).toBe("");
    expect(el.style.get("--back-progress")).toBe("0.4");
    expect(el.style.get("--back-edge")).toBe("-1");

    previewBack(1.7, -1);
    expect(el.style.get("--back-progress")).toBe("1");

    endPreview();
    expect(el.dataset.backTarget).toBeUndefined();
    expect(el.style.size).toBe(0);
  });
});
