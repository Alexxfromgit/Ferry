<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  // M3 floating action button: the screen's main action, in Ferry's magenta. Floating (phones
  // held upright) it's extended, and shrinks to its icon while the page scrolls down. In the
  // navigation rail (wide windows) it's the plain button at the rail's top, as M3 places it,
  // so it never covers the content.
  import { scale } from "svelte/transition";
  import { motion } from "../motion";
  import Icon from "./Icon.svelte";
  import type { IconName } from "./icons.generated";

  let {
    icon,
    label,
    extended = true,
    disabled = false,
    placement = "float",
    onclick,
  }: {
    icon: IconName;
    label: string;
    extended?: boolean;
    disabled?: boolean;
    placement?: "float" | "rail";
    onclick: () => void;
  } = $props();
</script>

<button
  class="fab"
  class:rail={placement === "rail"}
  class:extended={extended && placement === "float"}
  {disabled}
  transition:scale={{ duration: motion(200), start: 0.6 }}
  aria-label={label}
  title={placement === "rail" ? label : undefined}
  {onclick}
>
  <Icon name={icon} />
  <span class="text" aria-hidden="true">{label}</span>
</button>

<style>
  .fab,
  .fab:hover:not(:disabled) {
    position: fixed;
    z-index: 5;
    right: calc(16px + env(safe-area-inset-right));
    bottom: calc(var(--m3-bottom-inset, 0px) + 16px);
    display: flex;
    align-items: center;
    gap: 0;
    height: 56px;
    min-width: 56px;
    padding: 0 16px;
    border: none;
    border-radius: var(--md-shape-l);
    background-color: var(--md-sys-color-primary-container);
    color: var(--md-sys-color-on-primary-container);
    box-shadow: var(--md-elev-3);
    font-size: 1rem;
    font-weight: 600;
    transition:
      gap var(--md-dur-medium) var(--md-ease-emphasized),
      padding var(--md-dur-medium) var(--md-ease-emphasized),
      box-shadow var(--md-dur-short) linear,
      bottom var(--md-dur-medium) var(--md-ease-standard);
  }

  .fab:hover:not(:disabled) {
    box-shadow: var(--md-elev-3), 0 6px 18px -6px var(--md-sys-color-primary-container);
  }

  .fab.extended {
    gap: 12px;
    padding: 0 20px 0 16px;
  }

  /* In the rail: in the flow, a little lower than a floating one. */
  .fab.rail,
  .fab.rail:hover:not(:disabled) {
    position: relative;
    right: auto;
    bottom: auto;
    width: 56px;
    padding: 0;
    justify-content: center;
    box-shadow: var(--md-elev-1);
  }

  .fab:disabled {
    background-color: var(--md-sys-color-surface-container-highest);
  }

  /* The label folds away into the icon rather than vanishing. */
  .text {
    display: inline-block;
    max-width: 0;
    overflow: hidden;
    white-space: nowrap;
    opacity: 0;
    transition:
      max-width var(--md-dur-medium) var(--md-ease-emphasized),
      opacity var(--md-dur-short) linear;
  }

  .extended .text {
    max-width: 14em;
    opacity: 1;
  }
</style>
