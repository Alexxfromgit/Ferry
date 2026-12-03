// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** How the Android page is scrolled, for what reacts to it: the app bar's colour and title,
 *  and the floating button folding to its icon on the way down. */
export const page = $state({
  /** Content has moved under the app bar. */
  scrolled: false,
  /** The page's large title has gone under the app bar, which shows the short one. */
  collapsed: false,
  /** Extended floating buttons show their label: at the top, or scrolling back up. */
  extended: true,
});

let last = 0;

export function onPageScroll(top: number) {
  page.scrolled = top > 0;
  page.collapsed = top > 56;
  if (Math.abs(top - last) > 8) {
    page.extended = top < last || top < 24;
    last = top;
  }
}

export function resetPageScroll() {
  last = 0;
  page.scrolled = false;
  page.collapsed = false;
  page.extended = true;
}

/** Wide enough for the navigation rail and roomier layouts (M3's medium window class). */
export const WIDE = "(min-width: 600px)";

/** Short enough that vertical space comes first (M3's compact height: a phone on its side). */
export const SHORT = "(max-height: 480px)";
