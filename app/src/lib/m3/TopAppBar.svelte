<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  // M3 top app bar, the large kind: the screen's own <h1> is the large title in the content
  // below it. Once that scrolls away the short title slides into the bar, and the bar takes
  // the container colour so it stands apart from what passes under it.
  import type { Snippet } from "svelte";

  let {
    title,
    scrolled,
    collapsed,
    actions,
  }: { title: string; scrolled: boolean; collapsed: boolean; actions?: Snippet } = $props();
</script>

<header class="app-bar" class:scrolled>
  <!-- Hidden from screen readers: the page's <h1> is the heading they read. -->
  <span class="title" class:shown={collapsed} aria-hidden="true">{title}</span>
  {#if actions}<div class="actions">{@render actions()}</div>{/if}
</header>

<style>
  .app-bar {
    position: sticky;
    top: 0;
    z-index: 4;
    display: flex;
    align-items: center;
    gap: 4px;
    height: calc(var(--m3-app-bar) + env(safe-area-inset-top));
    padding: env(safe-area-inset-top) 4px 0 16px;
    background: color-mix(in srgb, var(--md-sys-color-surface) 0%, transparent);
    transition: background-color var(--md-dur-medium) var(--md-ease-standard);
  }

  .app-bar.scrolled {
    background: var(--md-sys-color-surface-container);
  }

  .title {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    font-size: 1.375rem;
    font-weight: 500;
    color: var(--md-sys-color-on-surface);
    opacity: 0;
    transform: translateY(8px);
    transition:
      opacity var(--md-dur-short) linear,
      transform var(--md-dur-medium) var(--md-ease-emphasized-decelerate);
  }

  .title.shown {
    opacity: 1;
    transform: none;
  }

  .actions {
    display: flex;
    align-items: center;
    gap: 4px;
  }
</style>
