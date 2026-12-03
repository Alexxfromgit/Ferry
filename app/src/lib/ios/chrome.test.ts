// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import { describe, expect, it, vi } from "vitest";
import { chromeSender, tabView, type Chrome } from "./chrome";

const chrome = (over: Partial<Chrome> = {}): Chrome => ({
  view: "receive",
  badges: [],
  visible: true,
  minimized: false,
  ...over,
});

describe("chromeSender", () => {
  const settle = () => new Promise((done) => setTimeout(done, 0));

  it("sends only when what the tab bar shows changes", async () => {
    const send = vi.fn(() => Promise.resolve());
    const update = chromeSender(send);
    update(chrome());
    await settle();
    update(chrome());
    await settle();
    update(chrome({ view: "send" }));
    await settle();
    update(chrome({ view: "send" }));
    await settle();
    expect(send).toHaveBeenCalledTimes(2);
    expect(send).toHaveBeenLastCalledWith(chrome({ view: "send" }));
  });

  it("sends one at a time, and then only the latest of what changed meanwhile", async () => {
    let finish = () => {};
    const send = vi.fn(() => new Promise<void>((done) => (finish = done)));
    const update = chromeSender(send);
    update(chrome({ view: "send" }));
    update(chrome({ view: "settings" }));
    update(chrome({ view: "receive", minimized: true }));
    expect(send).toHaveBeenCalledTimes(1);
    finish();
    await settle();
    expect(send).toHaveBeenCalledTimes(2);
    expect(send).toHaveBeenLastCalledWith(chrome({ view: "receive", minimized: true }));
    finish();
    await settle();
    expect(send).toHaveBeenCalledTimes(2);
  });

  it("tries a failed send again without waiting for a change", async () => {
    const send = vi.fn().mockRejectedValueOnce(new Error("no plugin")).mockResolvedValue(undefined);
    const update = chromeSender(send, 1);
    update(chrome());
    await new Promise((done) => setTimeout(done, 20));
    expect(send).toHaveBeenCalledTimes(2);
    expect(send).toHaveBeenLastCalledWith(chrome());
  });
});

describe("tabView", () => {
  it("takes Ferry's three tabs and nothing else", () => {
    expect(tabView("send")).toBe("send");
    expect(tabView("receive")).toBe("receive");
    expect(tabView("settings")).toBe("settings");
    expect(tabView("home")).toBeNull();
    expect(tabView(undefined)).toBeNull();
    expect(tabView(3)).toBeNull();
  });
});
