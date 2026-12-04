<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  // M3 snackbar for Ferry's toasts on Android: the same messages and timing (`toast` in the
  // store), sitting above the navigation bar and the floating button.
  import { fly } from "svelte/transition";
  import { cubicOut } from "svelte/easing";
  import { app } from "../store.svelte";
  import { motion } from "../motion";

  /** Lift it over the floating button, on screens that have one. */
  let { aboveFab = false }: { aboveFab?: boolean } = $props();
</script>

<!-- Screen readers hear the words from these two regions, which stay mounted (a live region
     that comes and goes, or changes its role, isn't reliably announced): errors interrupt,
     the rest waits its turn. The snackbar itself is for the eyes. Each toast's words are new
     text, so the same message twice is heard twice. -->
<div class="sr-only" role="status">
  {#key app.toast}{#if app.toast && !app.toast.error}<span>{app.toast.text}</span>{/if}{/key}
</div>
<div class="sr-only" role="alert">
  {#key app.toast}{#if app.toast?.error}<span>{app.toast.text}</span>{/if}{/key}
</div>

<div class="anchor" class:above-fab={aboveFab} aria-hidden="true">
  {#if app.toast}
    {#key app.toast}
      <div
        class="snackbar"
        class:error={app.toast.error}
        in:fly={{ y: 24, duration: motion(250), easing: cubicOut }}
        out:fly={{ y: 12, duration: motion(150) }}
      >
        {app.toast.text}
      </div>
    {/key}
  {/if}
</div>

<style>
  .anchor {
    position: fixed;
    z-index: 11;
    left: 0;
    right: 0;
    bottom: calc(var(--m3-bottom-inset, 0px) + 12px);
    display: grid;
    justify-items: center;
    padding: 0 12px;
    pointer-events: none;
    transition: bottom var(--md-dur-medium) var(--md-ease-standard);
  }

  .anchor.above-fab {
    bottom: calc(var(--m3-bottom-inset, 0px) + 84px);
  }

  .anchor > :global(*) {
    grid-area: 1 / 1;
  }

  .snackbar {
    width: min(100%, 600px);
    min-height: 48px;
    display: flex;
    align-items: center;
    padding: 14px 16px;
    border-radius: var(--md-shape-xs);
    background: var(--md-sys-color-inverse-surface);
    color: var(--md-sys-color-inverse-on-surface);
    box-shadow: var(--md-elev-3);
    font-size: 0.875rem;
    line-height: 1.25rem;
    pointer-events: auto;
  }

  .snackbar.error {
    background: var(--md-sys-color-error-container);
    color: var(--md-sys-color-on-error-container);
  }
</style>
