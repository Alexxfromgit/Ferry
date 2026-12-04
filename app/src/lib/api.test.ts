// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// Tests for api.ts's own logic: telling the phone about Back one request at a time.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

type Call = { enabled: boolean; resolve: () => void; reject: (err: unknown) => void };
let calls: Call[] = [];
const invoke = vi.fn((_cmd: string, args: { enabled: boolean }) =>
  new Promise<void>((resolve, reject) => calls.push({ enabled: args.enabled, resolve, reject })),
);
vi.mock("@tauri-apps/api/core", () => ({ invoke: (cmd: string, args: { enabled: boolean }) => invoke(cmd, args) }));

const { api, BACK_TIMEOUT_MS } = await import("./api");

/** Let the awaited requests' continuations run. */
const settle = () => new Promise((r) => setTimeout(r));

beforeEach(async () => {
  // Finish whatever a previous test left under way.
  while (calls.length > 0) {
    calls.shift()!.resolve();
    await settle();
  }
  calls = [];
  invoke.mockClear();
});

afterEach(() => {
  vi.useRealTimers();
});

describe("setBackEnabled", () => {
  it("sends one request at a time, and the latest wanted state last", async () => {
    const first = api.setBackEnabled(true);
    void api.setBackEnabled(false);
    const last = api.setBackEnabled(true);
    expect(calls.map((c) => c.enabled)).toEqual([true]);

    // The middle "off" was overtaken before it was sent, and the phone already has "on".
    calls[0].resolve();
    await settle();
    expect(calls.length).toBe(1);
    await expect(first).resolves.toBeUndefined();
    await expect(last).resolves.toBeUndefined();
  });

  it("sends a change made while a request is under way once that one is done", async () => {
    void api.setBackEnabled(true);
    const off = api.setBackEnabled(false);
    expect(calls.map((c) => c.enabled)).toEqual([true]);

    calls[0].resolve();
    await settle();
    expect(calls.map((c) => c.enabled)).toEqual([true, false]);
    calls[1].resolve();
    await expect(off).resolves.toBeUndefined();
  });

  it("sends again when asked again, even for the same state", async () => {
    void api.setBackEnabled(false);
    calls[0].resolve();
    await settle();
    const again = api.setBackEnabled(false);
    expect(calls.map((c) => c.enabled)).toEqual([false, false]);
    calls[1].resolve();
    await expect(again).resolves.toBeUndefined();
  });

  it("goes on after a failed request, and reports only the last one's failure", async () => {
    void api.setBackEnabled(true).catch(() => {});
    const off = api.setBackEnabled(false);
    calls[0].reject("no activity");
    await settle();
    expect(calls.map((c) => c.enabled)).toEqual([true, false]);
    calls[1].resolve();
    await expect(off).resolves.toBeUndefined();

    const failing = api.setBackEnabled(true);
    calls[2].reject("no activity");
    await expect(failing).rejects.toBe("no activity");
    // And the next request is sent as usual.
    void api.setBackEnabled(false);
    expect(calls.length).toBe(4);
  });

  it("goes on when a request never answers", async () => {
    vi.useFakeTimers();
    void api.setBackEnabled(true).catch(() => {});
    const off = api.setBackEnabled(false);
    expect(calls.map((c) => c.enabled)).toEqual([true]);

    // The first request hangs: once it has had its time, the next one goes anyway.
    await vi.advanceTimersByTimeAsync(BACK_TIMEOUT_MS - 1);
    expect(calls.length).toBe(1);
    await vi.advanceTimersByTimeAsync(1);
    expect(calls.map((c) => c.enabled)).toEqual([true, false]);
    calls[1].resolve();
    await expect(off).resolves.toBeUndefined();

    // And Back isn't stuck: later requests are sent as usual.
    void api.setBackEnabled(true);
    expect(calls.length).toBe(3);
    calls[2].resolve();
    await vi.advanceTimersByTimeAsync(0);
  });
});
