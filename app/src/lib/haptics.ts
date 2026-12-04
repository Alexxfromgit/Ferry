// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import { invoke } from "@tauri-apps/api/core";

/** What a haptic marks: a small step (a toggle, a tab), something done (a share made, a
 *  download finished, a link copied), or something refused (an error). Android plays the
 *  matching system feedback, so it follows the phone's touch-feedback setting. */
export type HapticKind = "tick" | "confirm" | "reject";

let enabled = false;

/** Only the Android build has haptics; set once the platform is known. */
export function enableHaptics(on: boolean) {
  enabled = on;
}

export function haptic(kind: HapticKind) {
  if (enabled) void invoke("haptic", { kind }).catch(() => {});
}
