// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** The iPhone's tab bar is native (Liquid Glass, drawn by SwiftUI over the page; see the
 *  plugin's Chrome.swift). The page says what it shows; its taps come back as `ferry-tab`. */

import type { View } from "../store.svelte";

/** A count on a tab: what it shows, and what VoiceOver reads after the tab's name. */
export interface Badge {
  view: View;
  count: string;
  text: string;
}

/** What the tab bar shows (Rust's `Chrome`). */
export interface Chrome {
  view: View;
  badges: Badge[];
  /** Hidden under the page's dialogs, the QR scanner and the intro. */
  visible: boolean;
  /** Scrolled down: the bar shrinks to its icons. */
  minimized: boolean;
}

/** Sends the tab bar's state only when it changes: effects rerun for reasons of their own,
 *  and each send crosses to Swift. One send at a time, so they arrive in order (each takes its
 *  own trip through Rust and Swift, which could otherwise overtake one another): changes made
 *  meanwhile are sent as one, the latest. A failed send is tried again a little later. */
export function chromeSender(
  send: (chrome: Chrome) => Promise<void>,
  retryMs = 500,
): (chrome: Chrome) => void {
  /** What Swift was last told. */
  let sent = "";
  /** The state to show, as JSON. */
  let wanted = "";
  let busy = false;

  const flush = () => {
    if (busy || wanted === sent) return;
    busy = true;
    const key = wanted;
    send(JSON.parse(key) as Chrome).then(
      () => {
        sent = key;
        busy = false;
        flush();
      },
      () => {
        busy = false;
        setTimeout(flush, retryMs);
      },
    );
  };

  return (chrome) => {
    wanted = JSON.stringify(chrome);
    flush();
  };
}

const VIEWS: readonly View[] = ["send", "receive", "settings"];

/** The view a `ferry-tab` event names, if it is one. */
export function tabView(payload: unknown): View | null {
  return VIEWS.find((view) => view === payload) ?? null;
}
