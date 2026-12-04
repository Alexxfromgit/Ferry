<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts" generics="T extends string">
  // M3 segmented button, single choice: the chosen segment is filled and shows a check in
  // place of its icon.
  import { haptic } from "../haptics";
  import Icon from "./Icon.svelte";
  import type { IconName } from "./icons.generated";

  let {
    options,
    value,
    onchange,
    label,
  }: {
    options: { value: T; label: string; icon: IconName; title?: string }[];
    value: T;
    onchange: (value: T) => void;
    label: string;
  } = $props();
</script>

<div class="segmented" role="group" aria-label={label}>
  {#each options as option (option.value)}
    {@const selected = option.value === value}
    <button
      type="button"
      class="segment"
      aria-pressed={selected}
      title={option.title}
      onclick={() => {
        if (!selected) haptic("tick");
        onchange(option.value);
      }}
    >
      <Icon name={selected ? "check" : option.icon} size={18} />
      {option.label}
    </button>
  {/each}
</div>

<style>
  .segmented {
    display: inline-flex;
  }

  .segment,
  .segment:hover:not(:disabled) {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    min-height: 40px;
    padding: 0 12px;
    border: 1px solid var(--md-sys-color-outline);
    border-radius: 0;
    color: var(--md-sys-color-on-surface);
    font-size: 0.875rem;
  }

  .segment + .segment {
    margin-left: -1px;
  }

  .segment:first-child {
    border-radius: var(--md-shape-full) 0 0 var(--md-shape-full);
  }

  .segment:last-child {
    border-radius: 0 var(--md-shape-full) var(--md-shape-full) 0;
  }

  .segment[aria-pressed="true"] {
    background-color: var(--md-sys-color-secondary-container);
    color: var(--md-sys-color-on-secondary-container);
  }

  .segment > :global(svg) {
    margin: 0;
  }
</style>
