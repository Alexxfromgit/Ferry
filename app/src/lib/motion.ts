// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** A transition length that drops to 0 when the person asked for reduced motion. Svelte
 *  transitions run through the Web Animations API, which app.css's reduced-motion rule
 *  doesn't reach. */
export function motion(ms: number): number {
  return typeof matchMedia === "function" && matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : ms;
}

/** How a script should scroll: smoothly, unless the person asked for reduced motion. A
 *  `behavior: "smooth"` scroll animates whatever app.css's reduced-motion rule says. ("auto"
 *  jumps, as no stylesheet here sets `scroll-behavior`.) */
export function scrollMotion(): ScrollBehavior {
  return motion(1) === 0 ? "auto" : "smooth";
}
