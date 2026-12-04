// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** On the iPhone the page's <dialog>s are sheets (ios.css), and they behave like iOS sheets:
 *  pulled down they follow the finger and close past a point or with a flick, a tap on the
 *  dimmed page around one closes it, and closing slides it away instead of cutting it off.
 *
 *  Closing goes through the dialog's own `close()` wherever it starts (a button, a form with
 *  `method="dialog"`, Escape on a keyboard, a swipe), so the components keep using the
 *  standard API and stay the same on the computer and on Android. */
import { motion } from "../motion";

/** Pulled down this far (a third of the sheet, at most this many points), a sheet closes. */
const CLOSE_DISTANCE = 160;
/** Let go moving down at least this fast (points per millisecond), it closes whatever the
 *  distance; moving back up this fast, it stays. */
const FLICK_DOWN = 0.5;
const FLICK_UP = -0.3;
/** The closing slide; the opening one is in ios.css. */
const CLOSE_MS = 300;
const CLOSE_EASE = "cubic-bezier(0.32, 0.72, 0, 1)";

/** Whether letting go of a sheet pulled down `offset` points, `height` tall, moving at
 *  `velocity` (points per millisecond, down is positive), closes it. */
export function releaseCloses(offset: number, height: number, velocity: number): boolean {
  if (offset <= 0) return false;
  if (velocity >= FLICK_DOWN) return true;
  if (velocity <= FLICK_UP) return false;
  return offset >= Math.min(height / 3, CLOSE_DISTANCE);
}

/** Where a sheet sits for a finger moved `dy` points since it touched: down, with the finger;
 *  up, a little and less the further it goes (as iOS sheets give), never more than 24. */
export function dragOffset(dy: number): number {
  return dy >= 0 ? dy : -Math.min(24, 3 * Math.sqrt(-dy));
}

/** The speed, in points per millisecond, of the last moments of a drag: `samples` are
 *  [time, position] pairs, oldest first. */
export function releaseVelocity(samples: readonly (readonly [number, number])[], window = 80): number {
  const last = samples.at(-1);
  if (!last) return 0;
  const first = samples.find(([t]) => last[0] - t <= window) ?? last;
  const dt = last[0] - first[0];
  return dt > 0 ? (last[1] - first[1]) / dt : 0;
}

/** A finger that rested this long (milliseconds) before letting go let go still. */
const REST_MS = 50;

/** The speed a drag lets go at, the finger leaving at time `liftAt` from position `liftY`:
 *  the speed of its last moves, or none if the finger rested before leaving (touchmove stops
 *  while it rests, so the moves alone would still say it was moving). If the finger moved
 *  since the last touchmove, the lift counts as a last move; if not, it doesn't (it would
 *  only slow a flick whose touchend came a frame late). */
export function liftVelocity(samples: readonly (readonly [number, number])[], liftAt: number, liftY?: number): number {
  const last = samples.at(-1);
  if (!last || liftAt - last[0] > REST_MS) return 0;
  if (liftY === undefined || liftY === last[1] || liftAt <= last[0]) return releaseVelocity(samples);
  return releaseVelocity([...samples, [liftAt, liftY]]);
}

/** A click at (x, y) landed outside `box`: on the dimmed page around a dialog (its
 *  ::backdrop, whose clicks go to the dialog), not on its own padding. */
export function outside(box: { left: number; top: number; right: number; bottom: number }, x: number, y: number): boolean {
  return x < box.left || x > box.right || y < box.top || y > box.bottom;
}

/** For a dialog's click handler: the click was on the page around it. */
export function backdropClick(e: MouseEvent, dialog: HTMLDialogElement | undefined | null): boolean {
  return !!dialog && e.target === dialog && outside(dialog.getBoundingClientRect(), e.clientX, e.clientY);
}

/** Make the page's dialogs behave as iOS sheets, until the returned function is called. */
export function installSheets(): () => void {
  const proto = HTMLDialogElement.prototype;
  const nativeClose = proto.close;
  const closing = new WeakSet<HTMLDialogElement>();

  /** Slide the sheet away (from wherever a drag left it), then really close it. */
  function close(this: HTMLDialogElement, value?: string) {
    const dialog = this;
    if (!dialog.open || closing.has(dialog)) return;
    if (motion(CLOSE_MS) === 0 || !dialog.isConnected) {
      nativeClose.call(dialog, value);
      return;
    }
    closing.add(dialog);
    // The keyboard goes first, as it does when a native sheet is dismissed.
    if (dialog.contains(document.activeElement)) (document.activeElement as HTMLElement).blur?.();
    for (const a of dialog.getAnimations()) a.finish();
    dialog.classList.add("ios-sheet-closing");
    dialog.style.transition = `transform ${CLOSE_MS}ms ${CLOSE_EASE}`;
    // Read the layout, so the slide starts from where the sheet is now.
    void dialog.offsetHeight;
    dialog.style.transform = "translateY(100%)";
    let done = false;
    const finish = () => {
      if (done) return;
      done = true;
      dialog.removeEventListener("transitionend", onEnd);
      nativeClose.call(dialog, value);
      dialog.classList.remove("ios-sheet-closing");
      dialog.style.removeProperty("transition");
      dialog.style.removeProperty("transform");
      dialog.style.removeProperty("--sheet-pull");
      closing.delete(dialog);
    };
    const onEnd = (e: TransitionEvent) => {
      if (e.target === dialog && e.propertyName === "transform") finish();
    };
    dialog.addEventListener("transitionend", onEnd);
    // If the transition never ends (the page was hidden meanwhile), close anyway.
    setTimeout(finish, CLOSE_MS + 150);
  }
  proto.close = close;

  // Escape on a keyboard, and the requests below, come as a cancel event; unless a dialog's
  // own handler stops it, close with the slide instead of the browser's instant close. The
  // listener goes on the dialog during capture, so it runs after the dialog's own.
  const onCancel = (e: Event) => {
    const dialog = e.target;
    if (!(dialog instanceof HTMLDialogElement)) return;
    dialog.addEventListener(
      "cancel",
      (late) => {
        if (late.defaultPrevented) return;
        late.preventDefault();
        dialog.close();
      },
      { once: true },
    );
  };
  const requestClose = (dialog: HTMLDialogElement) => dialog.dispatchEvent(new Event("cancel", { cancelable: true }));

  // A form with method="dialog" closes its dialog without calling close().
  const onSubmit = (e: SubmitEvent) => {
    const form = e.target as HTMLFormElement;
    const dialog = form.closest("dialog");
    if (form.method !== "dialog" || !dialog || e.defaultPrevented) return;
    e.preventDefault();
    dialog.close((e.submitter as HTMLButtonElement | null)?.value ?? "");
  };

  // A tap on the dimmed page around a sheet closes it.
  const onClick = (e: MouseEvent) => {
    const dialog = e.target;
    if (dialog instanceof HTMLDialogElement && dialog.open && backdropClick(e, dialog)) requestClose(dialog);
  };

  // Pulling a sheet down. Its listeners come and go with it: a page-wide touchmove listener
  // that can stop scrolling would make every scroll wait for the script.
  let drag: {
    dialog: HTMLDialogElement;
    startX: number;
    startY: number;
    active: boolean;
    samples: [number, number][];
  } | null = null;

  /** Give up the pull (a second finger joined it): the sheet goes back into place, unless it
   *  is already sliding away. */
  const abandon = () => {
    if (drag?.active && !closing.has(drag.dialog)) settle(drag.dialog);
    drag = null;
  };

  const onTouchStart = (e: TouchEvent) => {
    const dialog = e.currentTarget as HTMLDialogElement;
    const touch = e.touches[0];
    abandon();
    if (e.touches.length !== 1 || closing.has(dialog) || dialog.scrollTop > 0) return;
    // Fields keep their own gestures (moving the caret, selecting), and the page around the
    // sheet is for tapping.
    if ((e.target as Element).closest("input, textarea, select")) return;
    if (outside(dialog.getBoundingClientRect(), touch.clientX, touch.clientY)) return;
    drag = { dialog, startX: touch.clientX, startY: touch.clientY, active: false, samples: [] };
  };

  const onTouchMove = (e: TouchEvent) => {
    if (!drag || drag.dialog !== e.currentTarget) return;
    // A second finger that landed elsewhere (its touchstart went to another element).
    if (e.touches.length !== 1) {
      abandon();
      return;
    }
    const touch = e.touches[0];
    const dx = touch.clientX - drag.startX;
    const dy = touch.clientY - drag.startY;
    if (!drag.active) {
      if (dx === 0 && dy === 0) return;
      // The first move decides, as iOS can't hand a scroll that has started back to the page:
      // down (at the top of the sheet's content) pulls the sheet, anything else scrolls.
      if (dy <= 0 || Math.abs(dx) > Math.abs(dy) || drag.dialog.scrollTop > 0) {
        drag = null;
        return;
      }
      drag.active = true;
      for (const a of drag.dialog.getAnimations()) a.finish();
      drag.dialog.style.transition = "none";
    }
    e.preventDefault();
    const offset = dragOffset(dy);
    drag.dialog.style.transform = `translateY(${offset}px)`;
    drag.dialog.style.setProperty("--sheet-pull", String(Math.max(0, offset) / drag.dialog.offsetHeight));
    drag.samples.push([e.timeStamp, touch.clientY]);
    if (drag.samples.length > 12) drag.samples.shift();
  };

  const onTouchEnd = (e: TouchEvent) => {
    if (!drag || drag.dialog !== e.currentTarget) return;
    const { dialog, active, samples, startY } = drag;
    drag = null;
    if (!active) return;
    const liftY = e.changedTouches[0]?.clientY;
    const offset = dragOffset((liftY ?? samples.at(-1)?.[1] ?? startY) - startY);
    if (e.type === "touchend" && releaseCloses(offset, dialog.offsetHeight, liftVelocity(samples, e.timeStamp, liftY))) {
      requestClose(dialog);
      // Kept open by its page: back into place.
      if (!closing.has(dialog)) settle(dialog);
    } else {
      settle(dialog);
    }
  };

  /** Spring a sheet back to where it sits. */
  const settle = (dialog: HTMLDialogElement) => {
    dialog.style.transition = `transform ${motion(450)}ms var(--ios-spring)`;
    dialog.style.removeProperty("transform");
    dialog.style.removeProperty("--sheet-pull");
  };

  const touchListeners = [
    ["touchstart", onTouchStart, { passive: true }],
    ["touchmove", onTouchMove, { passive: false }],
    ["touchend", onTouchEnd, { passive: true }],
    ["touchcancel", onTouchEnd, { passive: true }],
  ] as const;
  const listening = new Set<HTMLDialogElement>();
  const follow = () => {
    const open = new Set(document.querySelectorAll<HTMLDialogElement>("dialog[open]"));
    for (const dialog of open) {
      if (listening.has(dialog)) continue;
      for (const [type, fn, options] of touchListeners) dialog.addEventListener(type, fn as EventListener, options);
      listening.add(dialog);
    }
    for (const dialog of listening) {
      if (open.has(dialog)) continue;
      for (const [type, fn] of touchListeners) dialog.removeEventListener(type, fn as EventListener);
      listening.delete(dialog);
    }
  };
  const observer = new MutationObserver(follow);
  observer.observe(document.body, { subtree: true, childList: true, attributes: true, attributeFilter: ["open"] });
  follow();

  document.addEventListener("cancel", onCancel, true);
  document.addEventListener("submit", onSubmit);
  document.addEventListener("click", onClick);

  return () => {
    proto.close = nativeClose;
    observer.disconnect();
    for (const dialog of listening) {
      for (const [type, fn] of touchListeners) dialog.removeEventListener(type, fn as EventListener);
    }
    listening.clear();
    document.removeEventListener("cancel", onCancel, true);
    document.removeEventListener("submit", onSubmit);
    document.removeEventListener("click", onClick);
  };
}
