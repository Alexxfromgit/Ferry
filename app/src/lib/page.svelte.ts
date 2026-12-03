// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** How a phone's page is scrolled, for what reacts to it. Android: the app bar's colour and
 *  title, and the floating button folding to its icon on the way down. iPhone: the top bar's
 *  material and inline title, and the tab bar shrinking on the way down. */
export const page = $state({
  /** Content has moved under the app bar. */
  scrolled: false,
  /** The page's large title has gone under the app bar, which shows the short one. */
  collapsed: false,
  /** Extended floating buttons show their label (and the iPhone's tab bar its words): at
   *  the top, or scrolling back up. */
  extended: true,
});

let last = 0;

/** The page scrolled to `top`, of at most `max`. iOS lets a page overshoot its ends and spring
 *  back; that bounce isn't the person scrolling, so it is clamped away (the bounce back from
 *  the bottom would otherwise count as scrolling up). */
export function onPageScroll(rawTop: number, max = Infinity) {
  const top = Math.min(Math.max(rawTop, 0), Math.max(max, 0));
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
