<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  import { pauseOffscreen } from "./ios/hero";
  import { open } from "./dialogs";
  import { flip } from "svelte/animate";
  import { slide } from "svelte/transition";
  import { app, isAndroid, isIos, isMobile, setPinned, setShareLayout, share, shareFromPhone, type ShareLayout } from "./store.svelte";
  import { bytes, exactCount } from "./format";
  import { onBack } from "./back.svelte";
  import { motion } from "./motion";
  import ShareStrip from "./ShareStrip.svelte";
  import ShareTicket from "./ShareTicket.svelte";
  import Icon from "./m3/Icon.svelte";
  import SegmentedButton from "./m3/SegmentedButton.svelte";
  import IosIcon from "./ios/Icon.svelte";

  /** The hero's aurora pauses out of sight (iPhone only; elsewhere there is none). */
  const heroMotion = (node: HTMLElement) => (isIos() ? pauseOffscreen(node) : undefined);

  /** Phones' list motion: items slide in and out, and the rest move over. On computers the
   *  lists change in place, as before. */
  const listMotion = $derived(isMobile() ? motion(300) : 0);

  const layouts: { value: ShareLayout; label: string; icon: "view_agenda" | "view_list"; title: string }[] = [
    { value: "tickets", label: "Tickets", icon: "view_agenda", title: "Full tickets" },
    { value: "compact", label: "Compact", icon: "view_list", title: "One line per ticket" },
  ];

  /** The share opened from the compact list, if any (one at a time). */
  let expanded = $state<string | null>(null);

  // A share that couldn't be turned back on opens, so its "Share again" is in view.
  let knownProblems = new Set<string>();
  $effect(() => {
    const ids = Object.keys(app.shareProblems);
    const fresh = ids.find((id) => !knownProblems.has(id));
    knownProblems = new Set(ids);
    if (fresh && app.shareLayout === "compact") expanded = fresh;
  });

  function toggle(id: string) {
    expanded = expanded === id ? null : id;
  }

  /** The opened share while it's on the page: in the compact list, and not removed. `expanded`
   *  outlives both (back in the compact list, the share is open again), so Back and Escape
   *  follow this instead, and aren't spent closing something no longer there. */
  const opened = $derived(
    app.shareLayout === "compact" && expanded !== null && app.shares.some((s) => s.id === expanded)
      ? expanded
      : null,
  );

  // Android's Back closes an opened ticket.
  $effect(() => {
    const id = opened;
    if (id && isAndroid())
      return onBack(
        () => (expanded = null),
        () => document.querySelector<HTMLElement>(`[data-share="${id}"] .opened`),
      );
  });

  function closeOnEscape(e: KeyboardEvent) {
    if (e.key === "Escape" && opened && !(e.target as Element | null)?.closest("dialog")) {
      // Handled here, so the tray panel doesn't also hide.
      e.preventDefault();
      const id = opened;
      expanded = null;
      // Return focus to the strip that was opened.
      queueMicrotask(() =>
        document.querySelector<HTMLElement>(`[data-share="${id}"] .open-btn`)?.focus(),
      );
    }
  }

  /** The hint's "pin Ferry" goes away once pinned, so focus moves to the pin it switched on. */
  function pinFromHint() {
    void setPinned(true);
    document.querySelector<HTMLElement>("nav .pin")?.focus();
  }

  async function pick(directory: boolean) {
    // Phones pick through the system's own pickers; Ferry copies what is picked, then shares it.
    if (isMobile()) return shareFromPhone(directory ? "folder" : "files");
    const picked = await open({ multiple: true, directory });
    if (!picked) return;
    await share(Array.isArray(picked) ? picked : [picked]);
  }

  const importPercent = $derived(
    app.importing && app.importing.totalBytes > 0
      ? (app.importing.doneBytes / app.importing.totalBytes) * 100
      : 0,
  );
</script>

<section class="dock" class:ios-hero={isIos()} use:heroMotion aria-label="Share files">
  {#if isMobile()}
    <h1>Send files straight from this phone</h1>
    <p class="muted lede">
      Choose files or a folder, or share them to Ferry from any app. Ferry keeps a copy and makes a
      ticket; they download directly from your phone while sharing is on.
    </p>
  {:else if app.panel}
    <h1>Send files straight from this computer</h1>
    <p class="muted lede">
      Ferry makes a ticket you can send to anyone; they download directly from you while Ferry is
      running.
    </p>
  {:else}
    <h1>Send files straight from this computer</h1>
    <p class="muted lede">
      Drop files or folders anywhere in this window, or choose them below. Ferry makes a ticket you
      can send to anyone; they download directly from you while Ferry is running.
    </p>
  {/if}

  <div class="pier glass" class:busy={!!app.importing}>
  {#if app.importing}
    <div class="importing" aria-live="polite">
      <p>
        {app.importing.copying ? "Copying the files into Ferry…" : "Preparing the ticket…"}
        {#if app.importing.totalBytes > 0}
          <span class="muted">{bytes(app.importing.doneBytes)} of {bytes(app.importing.totalBytes)}</span>
        {/if}
      </p>
      <div class="bar"><span style:width="{importPercent}%"></span></div>
      {#if app.importing.currentFile}
        <p class="muted file code">{app.importing.currentFile}</p>
      {/if}
    </div>
  {:else}
    <!-- The hint sits on its own line, so the buttons stay put when it changes (pinning the
         panel shortens it). -->
    <div class="actions">
      {#if isAndroid()}
        <div class="buttons">
          <button class="tonal" onclick={() => pick(true)}><Icon name="create_new_folder" size={18} />Choose a folder</button>
        </div>
      {:else}
      <div class="buttons">
        <button class="primary" onclick={() => pick(false)}>
          {#if isIos()}<IosIcon name="file-plus" />{/if}Choose files
        </button>
        <button onclick={() => pick(true)}>{#if isIos()}<IosIcon name="folder-plus" />{/if}Choose a folder</button>
      </div>
      {/if}
      {#if app.panel && !app.pinned}
        <p class="muted hint">
          or <button class="link" onclick={pinFromHint}>pin Ferry</button> and drop them here
        </p>
      {:else if !isMobile()}<p class="muted hint">or drop them here</p>{/if}
    </div>
  {/if}
  </div>
</section>

<section aria-label="Your shares">
  <div class="list-head">
    <h2>
      Shared now
      {#if app.shares.length > 0}<span class="h-count">{exactCount(app.shares.length)}</span>{/if}
    </h2>
    {#if app.shares.length > 0 && isAndroid()}
      <SegmentedButton label="List layout" options={layouts} value={app.shareLayout} onchange={setShareLayout} />
    {:else if app.shares.length > 0}
      <div class="layout" role="group" aria-label="List layout">
        <button
          class="quiet"
          aria-pressed={app.shareLayout === "tickets"}
          title="Full tickets"
          onclick={() => setShareLayout("tickets")}
        >
          <svg viewBox="0 0 20 20" width="16" height="16" aria-hidden="true">
            <g fill="none" stroke="currentColor" stroke-width="1.6">
              <rect x="2.5" y="3" width="15" height="6" rx="1.5" />
              <rect x="2.5" y="11" width="15" height="6" rx="1.5" />
            </g>
          </svg>
          Tickets
        </button>
        <button
          class="quiet"
          aria-pressed={app.shareLayout === "compact"}
          title="One line per ticket"
          onclick={() => setShareLayout("compact")}
        >
          <svg viewBox="0 0 20 20" width="16" height="16" aria-hidden="true">
            <g fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round">
              <line x1="3" y1="5" x2="17" y2="5" />
              <line x1="3" y1="10" x2="17" y2="10" />
              <line x1="3" y1="15" x2="17" y2="15" />
            </g>
          </svg>
          Compact
        </button>
      </div>
    {/if}
  </div>
  {#if app.shares.length === 0}
    <!-- With the artwork on, the mascot behind the page is this screen's illustration. -->
    <div class="empty" class:glass={app.showArtwork !== true} class:bare={app.showArtwork === true}>
      {#if app.showArtwork !== true && isAndroid()}
        <span class="empty-icon"><Icon name="qr_code_2" size={36} /></span>
      {:else if app.showArtwork !== true}
        <img src="/ferry-icon.png" alt="" width="96" height="96" />
      {/if}
      <p class="muted">
        Nothing is shared yet. Your first ticket will show up here, with a link to copy and a QR
        code for phones.
      </p>
    </div>
  {:else if app.shareLayout === "compact"}
    <!-- svelte-ignore a11y_no_noninteractive_element_interactions -->
    <ul class="strips" aria-label="Tickets" onkeydown={closeOnEscape}>
      {#each app.shares as s (s.id)}
        <li
          data-share={s.id}
          class:open={expanded === s.id}
          animate:flip={{ duration: listMotion }}
          transition:slide={{ duration: listMotion }}
        >
          <div class="strip-wrap">
            <ShareStrip share={s} activity={app.activity[s.id]} open={expanded === s.id} ontoggle={() => toggle(s.id)} />
          </div>
          {#if expanded === s.id}
            <div class="opened" transition:slide={{ duration: listMotion }}>
              <ShareTicket share={s} activity={app.activity[s.id]} />
            </div>
          {/if}
        </li>
      {/each}
    </ul>
  {:else}
    <div class="tickets">
      {#each app.shares as s (s.id)}
        <div animate:flip={{ duration: listMotion }} transition:slide={{ duration: listMotion }}>
          <ShareTicket share={s} activity={app.activity[s.id]} />
        </div>
      {/each}
    </div>
  {/if}
</section>

<style>
  /* ---- iPhone: the choice of files is the hero's; the shares follow as cards ---- */
  :global(.ios) .lede {
    margin: 8px 0 20px;
    font-size: var(--t-sm);
  }

  /* Under the hero, whose glass cards rule would otherwise frame the pier (it is .glass). */
  :global(.ios .ios-hero) .pier {
    padding: 0;
    border: none;
    border-radius: 0;
    background: none;
    box-shadow: none;
    backdrop-filter: none;
    -webkit-backdrop-filter: none;
  }

  :global(.ios .ios-hero) .pier.busy {
    padding: 16px;
    border-radius: var(--ios-r-l);
    background: rgb(16 10 20 / 0.58);
    box-shadow: inset 0 0 0 0.5px rgb(255 255 255 / 0.16);
    backdrop-filter: blur(22px) saturate(160%);
    -webkit-backdrop-filter: blur(22px) saturate(160%);
  }

  :global(.ios) .buttons {
    display: grid;
    gap: 10px;
  }

  :global(.ios) .list-head {
    margin-bottom: 14px;
  }

  /* Tickets / Compact: an iOS segmented control. */
  /* Its segments are 44-point targets; the capsule track (36) and the pill under the chosen
     one (32) are drawn inside them, the size of iOS 26's segmented control. */
  :global(.ios) .layout {
    position: relative;
    isolation: isolate;
    gap: 0;
    padding: 0 2px;
    border: none;
    background: none;
  }

  :global(.ios) .layout::before {
    content: "";
    position: absolute;
    inset: 4px 0;
    z-index: -2;
    border-radius: 999px;
    background: rgb(118 118 128 / 0.24);
  }

  :global(.ios) .layout button {
    position: relative;
    min-height: 44px;
    padding: 0 14px;
    border: none;
    border-radius: 999px;
    background: transparent;
    color: var(--ios-fg);
    font-size: var(--t-xs);
    font-weight: 600;
  }

  :global(.ios) .layout button::before {
    content: "";
    position: absolute;
    inset: 6px 0;
    z-index: -1;
    border-radius: 999px;
    background: rgb(99 99 102 / 0.9);
    box-shadow: 0 3px 8px rgb(0 0 0 / 0.12), 0 3px 1px rgb(0 0 0 / 0.04);
    opacity: 0;
    transform: scale(0.94);
    transition:
      opacity 220ms ease,
      transform 360ms var(--ios-spring);
  }

  /* The chosen segment is shown by its pill alone, not the computer's pressed tint. */
  :global(.ios) .layout button[aria-pressed="true"] {
    border: none;
    background: transparent;
    color: var(--ios-fg);
  }

  :global(.ios) .layout button[aria-pressed="true"]::before {
    opacity: 1;
    transform: none;
  }

  :global(.ios) .empty.glass {
    gap: 16px;
    padding: 16px;
    border-radius: var(--ios-r-l);
    font-size: var(--t-sm);
  }

  :global(.ios) .empty img {
    width: 64px;
    height: 64px;
    border-radius: 15px;
    box-shadow: 0 0 0 0.5px rgb(255 255 255 / 0.12);
  }

  :global(.ios) .strips,
  :global(.ios) .tickets {
    gap: 14px;
  }

  /* ---- Android ---- */
  /* The FAB (in App.svelte) makes tickets from files; the pier holds only the folder button,
     or the copy's progress in a card while one is under way. */
  :global(.m3) .pier {
    border: none;
    border-radius: var(--md-shape-l);
    padding: 0;
    background: none;
  }

  :global(.m3) .pier.busy {
    padding: 16px;
    background: var(--md-sys-color-surface-container-low);
  }

  :global(.m3) .list-head {
    flex-wrap: wrap;
    gap: 12px;
  }

  :global(.m3) .empty.glass {
    padding: 20px;
    border-radius: var(--md-shape-l);
  }

  .empty-icon {
    flex: none;
    display: grid;
    place-items: center;
    width: 64px;
    height: 64px;
    border-radius: var(--md-shape-l);
    background: var(--md-sys-color-secondary-container);
    color: var(--md-sys-color-on-secondary-container);
  }

  :global(.m3) .strip-wrap,
  :global(.m3) li.open .strip-wrap {
    filter: none;
  }

  /* ---- Everywhere ---- */
  .dock {
    max-width: 62ch;
    margin-bottom: 2.75rem;
  }

  .lede {
    margin: 0.6rem 0 1.25rem;
  }

  .pier {
    border-radius: 14px;
    padding: 1.1rem 1.2rem;
    border-style: dashed;
    border-color: rgb(255 45 149 / 0.32);
  }

  .actions {
    display: grid;
    gap: 0.55rem;
  }

  .buttons {
    display: flex;
    flex-wrap: wrap;
    gap: 0.6rem;
  }

  .hint {
    font-size: var(--t-sm);
  }

  .importing {
    display: grid;
    gap: 0.4rem;
  }

  .file {
    font-size: var(--t-xs);
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
  }

  .list-head {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 1rem;
    max-width: 800px;
    margin-bottom: 1rem;
  }

  .layout {
    display: inline-flex;
    gap: 0.15rem;
    padding: 0.15rem;
    border-radius: 11px;
    border: 1px solid var(--glass-edge);
    background: var(--glass);
  }

  .layout button {
    display: inline-flex;
    align-items: center;
    gap: 0.4rem;
    padding: 0.3rem 0.7rem;
    border-radius: 8px;
    font-size: var(--t-xs);
  }

  .layout button[aria-pressed="true"] {
    color: var(--ink);
    background: var(--magenta-soft);
    border-color: rgb(255 45 149 / 0.35);
  }

  .strips {
    list-style: none;
    margin: 0;
    padding: 0;
    display: grid;
    gap: 0.5rem;
    max-width: 800px;
  }

  .strip-wrap {
    filter: drop-shadow(0 6px 14px rgb(0 0 0 / 0.45));
  }

  li.open .strip-wrap {
    filter: drop-shadow(0 6px 14px rgb(0 0 0 / 0.45)) drop-shadow(0 0 14px rgb(255 45 149 / 0.25));
  }

  .opened {
    margin: 0.6rem 0 0.9rem;
  }

  .empty {
    display: flex;
    align-items: center;
    gap: 1.2rem;
    max-width: 620px;
    padding: 1rem 1.2rem;
    border-radius: 14px;
  }

  .empty.bare {
    max-width: 44ch;
    padding: 0;
  }

  .empty img {
    flex: none;
    border-radius: 14px;
    box-shadow: 0 0 0 1px rgb(255 45 149 / 0.4), 0 0 26px -4px var(--magenta-glow);
  }

  .tickets {
    display: grid;
    gap: 1.4rem;
    max-width: 800px;
  }

  /* "pin Ferry" in the drop hint: a word in the sentence, not a button shape. */
  .hint .link,
  .hint .link:hover:not(:disabled) {
    display: inline;
    padding: 0;
    border: 0;
    background: none;
    font: inherit;
    color: var(--ink);
    text-decoration: underline;
    text-decoration-color: rgb(255 45 149 / 0.6);
    text-underline-offset: 2px;
  }

  .hint .link:hover:not(:disabled) {
    color: var(--magenta);
  }
</style>
