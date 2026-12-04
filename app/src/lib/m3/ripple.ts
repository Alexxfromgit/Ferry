// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** M3 touch ripples, for every button and switch on the page from one listener, so components
 *  don't each opt in. The ripple grows from the touch point, then fades once the finger lifts. */

const TARGETS = "button:not(:disabled), [role='switch'], .m3-ripple-target";

export function installRipples(root: HTMLElement = document.body): () => void {
  function down(e: PointerEvent) {
    if (e.button !== 0) return;
    let target = (e.target as Element | null)?.closest<HTMLElement>(TARGETS);
    // A control marked data-no-ripple ripples only in its own target part, if it has one (the
    // navigation's indicator pill), wherever it is pressed.
    if (target?.hasAttribute("data-no-ripple")) target = target.querySelector<HTMLElement>(".m3-ripple-target");
    if (!target) return;
    // A control whose touch area is bigger than itself (a strip-wide overlay) names, as a
    // selector, the ancestor its ripple fills instead; it isn't repositioned to hold one.
    const hostSelector = target.dataset.rippleHost;
    if (hostSelector) target = target.parentElement?.closest<HTMLElement>(hostSelector) ?? null;
    if (!target) return;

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
