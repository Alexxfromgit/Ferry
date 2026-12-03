// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
/** Android's Back, inside Ferry. Whatever can be backed out of (an open dialog, an opened
 *  share, a preview, a tab other than the first) registers here while it's showing; Back
 *  closes the latest one. With nothing left, Back leaves Ferry as the system does.
 *
 *  The phone reports the back gesture as it happens (`ferry-back` events), so what's about to
 *  close follows the finger: the M3 predictive-back preview. */

import { untrack } from "svelte";

interface Entry {
  id: number;
  close: () => void;
  /** What follows the gesture; none for things with nothing to show. */
  target?: () => HTMLElement | null | undefined;
}

let nextId = 0;
const stack = $state<Entry[]>([]);
/** In-page <dialog>s open right now, tracked by `watchDialogs`. */
const dialogs = $state<HTMLDialogElement[]>([]);

/** Register something Back closes. Returns its removal, for when it closes another way:
 *  `$effect(() => { if (open) return onBack(() => (open = false)); })`. */
export function onBack(close: () => void, target?: Entry["target"]): () => void {
  const id = nextId++;
  // Untracked: it's called from effects, which mustn't come to depend on the stack itself.
  untrack(() => stack.push({ id, close, target }));
  return () =>
    untrack(() => {
      const i = stack.findIndex((e) => e.id === id);
      if (i >= 0) stack.splice(i, 1);
    });
}

/** One of the page's <dialog>s is open (once `watchDialogs` is watching). */
export function dialogOpen(): boolean {
  return dialogs.length > 0;
}

export function canGoBack(): boolean {
  return stack.length > 0 || dialogs.length > 0;
}

/** Close the latest thing open. Dialogs come first: they sit over everything else. */
export function goBack(): boolean {
  endPreview();
  const dialog = dialogs.at(-1);
  if (dialog) {
    // As Escape would: a dialog can refuse by cancelling the event.
    if (dialog.dispatchEvent(new Event("cancel", { cancelable: true }))) dialog.close();
    return true;
  }
  const entry = stack.pop();
  if (!entry) return false;
  entry.close();
  return true;
}

let previewing: HTMLElement | null = null;

function topTarget(): HTMLElement | null {
  const dialog = dialogs.at(-1);
  if (dialog) return dialog;
  return stack.at(-1)?.target?.() ?? null;
}

/** The gesture moved: `progress` 0–1, from the left edge (`edge` 1) or the right (-1). */
export function previewBack(progress: number, edge: 1 | -1) {
  const el = previewing ?? topTarget();
  if (!el) return;
  previewing = el;
  el.dataset.backTarget = "";
  el.style.setProperty("--back-progress", String(Math.min(1, Math.max(0, progress))));
  el.style.setProperty("--back-edge", String(edge));
}

/** The gesture was let go of without going back, or Back went ahead: settle the preview. */
export function endPreview() {
  if (!previewing) return;
  delete previewing.dataset.backTarget;
  previewing.style.removeProperty("--back-progress");
  previewing.style.removeProperty("--back-edge");
  previewing = null;
}

/** Track the page's open <dialog>s, so Back closes them as Escape does on a computer. */
export function watchDialogs(root: Node = document.body): () => void {
  const scan = () => untrack(() => {
    const open = [...document.querySelectorAll<HTMLDialogElement>("dialog[open]")];
    // Keep the order they opened in; only changes are applied, so the state stays quiet.
    const kept = dialogs.filter((d) => open.includes(d));
    const added = open.filter((d) => !kept.includes(d));
    if (added.length > 0 || kept.length !== dialogs.length) dialogs.splice(0, dialogs.length, ...kept, ...added);
  });
  const observer = new MutationObserver(scan);
  observer.observe(root, { subtree: true, childList: true, attributes: true, attributeFilter: ["open"] });
  scan();
  return () => observer.disconnect();
}

/** For tests: forget everything registered. */
export function resetBack() {
  stack.length = 0;
  dialogs.length = 0;
  previewing = null;
}
