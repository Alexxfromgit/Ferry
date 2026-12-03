<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  // M3 navigation: a bar along the bottom on phones held upright, a rail down the leading edge
  // on wider screens (tablets, foldables, Chromebooks, phones on their side). Icons over
  // labels; the current destination sits in a pill that grows out from its icon.
  import type { Snippet } from "svelte";
  import type { View } from "../store.svelte";
  import Icon from "./Icon.svelte";
  import type { NavItem } from "./nav";

  let {
    variant,
    items,
    current,
    onselect,
    header,
    footer,
  }: {
    variant: "bar" | "rail";
    items: NavItem[];
    current: View;
    onselect: (id: View) => void;
    /** The top of the rail: the screen's floating action button, if it has one (Ferry's logo
     *  otherwise). */
    header?: Snippet;
    /** Under the destinations, at the foot of the rail. */
    footer?: Snippet;
  } = $props();
</script>

<nav class="nav-{variant}" aria-label="Main">
  {#if variant === "rail"}
    <!-- A fixed-height slot, so the destinations stay put as the FAB comes and goes. -->
    <div class="rail-top">
      {#if header}{@render header()}{:else}<img class="logo" src="/ferry-icon.png" alt="" width="40" height="40" />{/if}
    </div>
  {/if}
  <div class="items">
    {#each items as item (item.id)}
      {@const active = item.id === current}
      <button
        class="item"
        class:active
        aria-current={active ? "page" : undefined}
        title={item.badgeText}
        data-no-ripple
        onclick={() => onselect(item.id)}
      >
        <span class="indicator m3-ripple-target">
          <Icon name={active ? item.activeIcon : item.icon} />
          {#if item.badge}<span class="badge" aria-hidden="true">{item.badge}</span>{/if}
        </span>
        <span class="label">{item.label}</span>
        {#if item.badgeText}<span class="sr-only">, {item.badgeText}</span>{/if}
      </button>
    {/each}
  </div>
  {#if footer && variant === "rail"}<div class="footer">{@render footer()}</div>{/if}
</nav>

<style>
  nav {
    background: var(--md-sys-color-surface-container);
  }

  /* ---- Bar: 80dp tall, destinations share the width ---- */
  .nav-bar {
    height: calc(var(--m3-nav-bar) + env(safe-area-inset-bottom));
    padding: 0 env(safe-area-inset-right) env(safe-area-inset-bottom) env(safe-area-inset-left);
  }

  .nav-bar .items {
    display: flex;
    height: 100%;
  }

  .nav-bar .item {
    flex: 1;
    padding: 12px 0 16px;
  }

  /* ---- Rail: 80dp wide, destinations stacked under the logo ---- */
  .nav-rail {
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 28px;
    width: calc(80px + env(safe-area-inset-left));
    height: 100%;
    padding: calc(16px + env(safe-area-inset-top)) 0 calc(20px + env(safe-area-inset-bottom))
      env(safe-area-inset-left);
    /* A phone on its side is short: never cut a destination off. */
    overflow-y: auto;
    scrollbar-width: none;
  }

  .rail-top {
    flex: none;
    display: grid;
    place-items: center;
    height: 56px;
  }

  @media (max-height: 420px) {
    .nav-rail {
      gap: 16px;
      padding-top: calc(12px + env(safe-area-inset-top));
      padding-bottom: calc(12px + env(safe-area-inset-bottom));
    }
  }

  .logo {
    border-radius: var(--md-shape-m);
  }

  .nav-rail .items {
    display: grid;
    gap: 12px;
  }

  .nav-rail .indicator {
    width: 56px;
  }

  .footer {
    flex: none;
    margin-top: auto;
  }

  /* ---- Destinations ---- */
  .item,
  .item:hover:not(:disabled) {
    display: flex;
    flex-direction: column;
    align-items: center;
    justify-content: center;
    gap: 4px;
    min-height: 0;
    border: none;
    border-radius: 0;
    background: none;
    color: var(--md-sys-color-on-surface-variant);
  }

  .nav-rail .item {
    padding: 0;
  }

  .indicator {
    position: relative;
    display: grid;
    place-items: center;
    width: 64px;
    height: 32px;
    border-radius: var(--md-shape-full);
  }

  .indicator::before {
    content: "";
    position: absolute;
    inset: 0;
    border-radius: inherit;
    background: var(--md-sys-color-secondary-container);
    transform: scaleX(0.4);
    opacity: 0;
    transition:
      transform var(--md-dur-medium) var(--md-ease-emphasized-decelerate),
      opacity var(--md-dur-short) linear;
  }

  @media (hover: hover) {
    .item:hover .indicator::after {
      content: "";
      position: absolute;
      inset: 0;
      border-radius: inherit;
      background: currentColor;
      opacity: var(--md-state-hover);
    }
  }

  .indicator > :global(svg) {
    position: relative;
  }

  .active .indicator {
    color: var(--md-sys-color-on-secondary-container);
  }

  .active .indicator::before {
    transform: scaleX(1);
    opacity: 1;
  }

  .label {
    font-size: 0.75rem;
    font-weight: 560;
    letter-spacing: 0.04em;
    line-height: 1rem;
  }

  .active .label {
    color: var(--md-sys-color-on-surface);
    font-weight: 700;
  }

  .badge {
    position: absolute;
    top: 2px;
    left: calc(50% + 4px);
    min-width: 16px;
    min-height: 16px;
    padding: 0 4px;
    border-radius: var(--md-shape-full);
    background: var(--md-sys-color-error);
    color: var(--md-sys-color-on-error);
    font-size: 11px;
    font-weight: 600;
    /* Unitless, so the badge grows with the phone's font size rather than clip its number. */
    line-height: 1.45;
    text-align: center;
    font-variant-numeric: tabular-nums;
  }
</style>
