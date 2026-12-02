// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import type { View } from "../store.svelte";
import type { IconName } from "./icons.generated";

/** A destination in the navigation bar or rail. `badge` is the compact count shown on the icon
 *  (none when empty) and `badgeText` its words for screen readers and the tooltip. */
export interface NavItem {
  id: View;
  label: string;
  icon: IconName;
  activeIcon: IconName;
  badge?: string;
  badgeText?: string;
}
