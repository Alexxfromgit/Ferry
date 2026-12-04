// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** The iPhone's text size (Settings › Display & Brightness › Text Size, and Accessibility's
 *  Larger Text) for the page. WebKit gives `font: -apple-system-body` the body size the person
 *  chose, 17 points at the standard size, and changes it when they do; ios.css multiplies its
 *  text sizes by the ratio, `--ios-type`. */

/** The body size at the standard text size. */
const STANDARD_BODY = 17;
/** Text follows the setting down to the smallest size (14 points) and up to about twice the
 *  standard, the second of the accessibility sizes. Past that the page's lines would hold a
 *  word or two; the tab bar's labels show enlarged when held instead (as iOS's own do). */
const SMALLEST = 14 / STANDARD_BODY;
const LARGEST = 2;

/** How much larger than standard text should be, for a body size in pixels. */
export function typeScale(bodyPx: number): number {
  if (!Number.isFinite(bodyPx) || bodyPx <= 0) return 1;
  const scale = bodyPx / STANDARD_BODY;
  return Math.round(Math.min(LARGEST, Math.max(SMALLEST, scale)) * 1000) / 1000;
}

/** Keep `--ios-type` on the page's root in step with the text size, until the returned
 *  function is called. */
export function followTextSize(root: HTMLElement = document.documentElement): () => void {
  const probe = document.createElement("span");
  probe.setAttribute("aria-hidden", "true");
  probe.textContent = "Ferry";
  probe.style.cssText =
    "font: -apple-system-body; position: absolute; visibility: hidden; pointer-events: none; white-space: nowrap; top: -100px; left: 0";
  document.body.append(probe);
  const update = () => {
    root.style.setProperty("--ios-type", String(typeScale(parseFloat(getComputedStyle(probe).fontSize))));
  };
  // A new text size changes the probe's size, while the app is open or when it comes back.
  const observer = new ResizeObserver(update);
  observer.observe(probe);
  update();
  return () => {
    observer.disconnect();
    probe.remove();
    root.style.removeProperty("--ios-type");
  };
}
