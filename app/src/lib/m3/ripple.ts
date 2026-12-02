// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** M3 touch ripples, for every button and switch on the page from one listener, so components
 *  don't each opt in. The ripple grows from the touch point, then fades once the finger lifts. */

const TARGETS = "button:not(:disabled), [role='switch'], .m3-ripple-target";

export function installRipples(root: HTMLElement = document.body): () => void {
  function down(e: PointerEvent) {
    if (e.button !== 0) return;
    const target = (e.target as Element | null)?.closest<HTMLElement>(TARGETS);
    if (!target || target.closest("[data-no-ripple]")) return;

    const rect = target.getBoundingClientRect();
    // Big enough to cover the farthest corner from the touch point.
    const x = e.clientX - rect.left;
    const y = e.clientY - rect.top;
    const radius = Math.hypot(Math.max(x, rect.width - x), Math.max(y, rect.height - y));

    const host = document.createElement("span");
    host.className = "m3-ripple-host";
    host.setAttribute("aria-hidden", "true");
    const ripple = document.createElement("span");
    ripple.className = "m3-ripple";
    Object.assign(ripple.style, {
      width: `${radius * 2}px`,
      height: `${radius * 2}px`,
      left: `${x - radius}px`,
      top: `${y - radius}px`,
    });
    host.append(ripple);
    if (getComputedStyle(target).position === "static") target.style.position = "relative";
    target.append(host);

    const grown = new Promise((resolve) => ripple.addEventListener("animationend", resolve, { once: true }));
    const lifted = new Promise((resolve) => {
      const done = () => {
        removeEventListener("pointerup", done);
        removeEventListener("pointercancel", done);
        resolve(undefined);
      };
      addEventListener("pointerup", done);
      addEventListener("pointercancel", done);
    });
    // Reduced motion: no animation runs, so don't wait for one.
    const animating = getComputedStyle(ripple).animationName !== "none";
    void Promise.all([animating ? grown : null, lifted]).then(() => {
      ripple.classList.add("out");
      setTimeout(() => host.remove(), 320);
    });
  }

  root.addEventListener("pointerdown", down);
  return () => root.removeEventListener("pointerdown", down);
}
