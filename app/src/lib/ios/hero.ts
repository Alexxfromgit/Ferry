// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** A Svelte action for the iPhone's hero: its aurora (ios.css) stops moving while it's out of
 *  sight, scrolled away or on a tab that isn't shown, so it costs nothing there. */
export function pauseOffscreen(node: HTMLElement): { destroy(): void } | undefined {
  if (typeof IntersectionObserver !== "function") return;
  const observer = new IntersectionObserver((entries) => {
    const seen = entries.at(-1)?.isIntersecting ?? true;
    node.classList.toggle("ios-hero-idle", !seen);
  });
  observer.observe(node);
  return { destroy: () => observer.disconnect() };
}
