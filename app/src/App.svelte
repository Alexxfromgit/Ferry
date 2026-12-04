<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  import { onMount } from "svelte";
  import { fade } from "svelte/transition";
  import {
    activeDownloadCount,
    app,
    init,
    isAndroid,
    isIos,
    isMobile,
    navigate,
    receive,
    setPinned,
    shareFromPhone,
    splashing,
    toast,
    type View,
  } from "./lib/store.svelte";
  import { compactCount, exactCount } from "./lib/format";
  import { api, message } from "./lib/api";
  import SendView from "./lib/SendView.svelte";
  import ReceiveView from "./lib/ReceiveView.svelte";
  import SettingsView from "./lib/SettingsView.svelte";
  import { initUpdates, updates } from "./lib/updates.svelte";
  import Scene, { type SceneMode } from "./lib/Scene.svelte";
  import Splash from "./lib/Splash.svelte";
  import { motion, scrollMotion } from "./lib/motion";
  import { listen } from "@tauri-apps/api/event";
  import { canGoBack, dialogOpen, endPreview, goBack, onBack, previewBack, watchDialogs } from "./lib/back.svelte";
  import { haptic } from "./lib/haptics";
  import Fab from "./lib/m3/Fab.svelte";
  import Icon from "./lib/m3/Icon.svelte";
  import Navigation from "./lib/m3/Navigation.svelte";
  import Snackbar from "./lib/m3/Snackbar.svelte";
  import TopAppBar from "./lib/m3/TopAppBar.svelte";
  import type { NavItem } from "./lib/m3/nav";
  import { onPageScroll, page, resetPageScroll, SHORT, WIDE } from "./lib/page.svelte";
  import { installRipples } from "./lib/m3/ripple";
  import IosIcon from "./lib/ios/Icon.svelte";
  import { chromeSender, tabView } from "./lib/ios/chrome";
  import { installSheets } from "./lib/ios/sheet";
  import { followTextSize } from "./lib/ios/type";


  onMount(() => {
    init()
      .catch((err) => toast(`Ferry couldn't start: ${message(err)}`, true))
      .finally(() => (app.ready = true));
    return initUpdates();
  });

  /** What a drop would do, shown on the overlay and announced to screen readers. */
  const drop = $derived(
    app.dragKind === "tickets"
      ? { title: "Drop to open the ticket", detail: "Ferry shows what's inside before anything downloads." }
      : { title: "Drop to make a ticket", detail: "The files stay where they are. Ferry shares them from this computer." },
  );

  /** The mascot is the illustration on an empty screen and recedes once content covers her. */
  const sceneMode = $derived.by<SceneMode>(() => {
    if (app.dragging) return "drop";
    if (app.view === "send") return app.shares.length === 0 && !app.importing ? "hero" : "ambient";
    if (app.view === "receive") {
      const busy = receive.preview || receive.problem || receive.lockedLink;
      return app.downloads.length === 0 && !busy ? "hero" : "ambient";
    }
    return "ambient";
  });

  const tabs: { id: View; label: string }[] = [
    { id: "send", label: "Send" },
    { id: "receive", label: "Receive" },
    { id: "settings", label: "Settings" },
  ];

  /** What each tab's badge counts, with the words for its tooltip and screen readers. */
  const badges = $derived<Record<View, { n: number; one: string; many: string }>>({
    send: { n: app.shares.length, one: "share", many: "shares" },
    receive: { n: activeDownloadCount(), one: "download in progress", many: "downloads in progress" },
    settings: { n: 0, one: "", many: "" },
  });

  function badgeText(b: { n: number; one: string; many: string }): string {
    return `${exactCount(b.n)} ${b.n === 1 ? b.one : b.many}`;
  }

  async function viewUpdate() {
    // Settings may come in through a view transition, after navigate() returns.
    await navigate("settings");
    document.getElementById("updates-heading")?.focus();
  }

  /** Escape puts the panel away, unless something on the page used it (closing a dialog or an
   *  expanded share) or an input method (cancelling what's being composed). Those handlers may
   *  run after this one, so it decides once they all have. */
  function escapeHidesPanel(e: KeyboardEvent) {
    if (!app.panel || e.key !== "Escape" || e.isComposing || document.querySelector("dialog[open]")) return;
    setTimeout(() => {
      if (!e.defaultPrevented) void api.hidePanel().catch(() => {});
    });
  }

  /** Phone-shaped screens: the phone itself, or the narrow tray panel. */
  const narrow = $derived(isMobile() || app.panel);

  const reach = $derived.by(() => {
    if (!app.status) return { level: "off", text: "Starting…" };
    if (app.status.relayUrl) return { level: "on", text: "Reachable from anywhere" };
    if (app.status.directAddresses.length > 0)
      return { level: "local", text: "Reachable on this network only" };
    return { level: "off", text: "Offline" };
  });

  // ---- Android: Material 3 ----

  const NAV_ICONS = {
    send: ["send", "send-fill"],
    receive: ["download", "download-fill"],
    settings: ["settings", "settings-fill"],
  } as const;

  const navItems = $derived<NavItem[]>(
    tabs.map((tab) => ({
      id: tab.id,
      label: tab.label,
      icon: NAV_ICONS[tab.id][0],
      activeIcon: NAV_ICONS[tab.id][1],
      badge: badges[tab.id].n > 0 ? compactCount(badges[tab.id].n) : undefined,
      badgeText: badges[tab.id].n > 0 ? badgeText(badges[tab.id]) : undefined,
    })),
  );

  let scroller = $state<HTMLElement | null>(null);

  function select(view: View) {
    if (view === app.view) {
      // Tapping the current destination goes back to its top, as Android apps do.
      scroller?.scrollTo({ top: 0, behavior: scrollMotion() });
      return;
    }
    haptic("tick");
    navigate(view);
  }

  /** Follow a media query while the Android skin is up. */
  function media(query: string, set: (matches: boolean) => void) {
    $effect(() => {
      if (!isAndroid()) return;
      const list = matchMedia(query);
      const changed = () => set(list.matches);
      changed();
      list.addEventListener("change", changed);
      return () => list.removeEventListener("change", changed);
    });
  }

  /** Wide windows (tablets, phones on their side) get the rail instead of the bottom bar. */
  const matches = (query: string) => typeof matchMedia === "function" && matchMedia(query).matches;
  let wide = $state(matches(WIDE));
  media(WIDE, (m) => (wide = m));
  /** Phones on their side are short as well: the rail holds the status, so the top app bar
   *  would be an empty strip taking a sixth of the height. It goes; the page's heading stays. */
  let short = $state(matches(SHORT));
  media(SHORT, (m) => (short = m));
  const appBar = $derived(!(wide && short));
  /** The on-screen keyboard is up. The bottom navigation bar and the floating button step
   *  aside while it is, as in Android's own apps, rather than ride on top of it and leave
   *  the field being typed in a sliver of the screen. Android says so (MainActivity, which
   *  lifts the page above the keyboard): the page's own height can't tell the keyboard from
   *  split screen making the window shorter. */
  let keyboard = $state(false);
  $effect(() => {
    if (!isAndroid()) return;
    const stop = listen<boolean>("ferry-keyboard", ({ payload }) => (keyboard = payload));
    return () => void stop.then((unlisten) => unlisten());
  });
  $effect(() => {
    document.documentElement.classList.toggle("m3-keyboard", keyboard);
  });

  /** Send's floating button: in the rail on wide windows, over the content otherwise. M3
   *  doesn't disable a FAB: while files are being copied it goes, and the page shows the copy. */
  const fab = $derived(app.view === "send" && !app.importing);

  function chooseFiles() {
    void shareFromPhone("files");
  }

  function scrolled(el: HTMLElement) {
    onPageScroll(el.scrollTop, el.scrollHeight - el.clientHeight);
  }

  // Each destination opens at its top.
  $effect(() => {
    void app.view;
    if (scroller) scroller.scrollTop = 0;
    resetPageScroll();
  });

  $effect(() => {
    if (isAndroid()) return installRipples();
  });

  $effect(() => {
    if (!isMobile()) return;
    // Android's Back closes open dialogs; the iPhone's tab bar steps aside for them.
    const stopDialogs = watchDialogs();
    // Switches and radio buttons tick as they change.
    const tick = (e: Event) => {
      const input = e.target as HTMLInputElement;
      if (input.type === "checkbox" || input.type === "radio") haptic("tick");
    };
    document.addEventListener("change", tick);
    return () => {
      stopDialogs();
      document.removeEventListener("change", tick);
    };
  });

  // Back from another tab returns to Receive, where phones open; Back from there leaves.
  $effect(() => {
    if (isAndroid() && app.view !== "receive") return onBack(() => navigate("receive"), () => scroller);
  });

  // Ferry takes Back only while something in it is open to go back from; otherwise Back is
  // the activity's, which sends Ferry to the background.
  $effect(() => {
    if (isAndroid()) void api.setBackEnabled(canGoBack()).catch(() => {});
  });

  type BackGesture = { phase: "started" | "progress" | "cancelled" | "invoked"; progress: number; edge: 1 | -1 };
  $effect(() => {
    if (!isAndroid()) return;
    const stop = listen<BackGesture>("ferry-back", ({ payload }) => {
      // Nothing left to close (it closed another way as Back came in): hand Back to the
      // system again, so the next press leaves Ferry rather than doing nothing.
      if (payload.phase === "invoked") {
        if (!goBack()) void api.setBackEnabled(false).catch(() => {});
      }
      else if (payload.phase === "cancelled") endPreview();
      else previewBack(payload.progress, payload.edge);
    });
    return () => void stop.then((unlisten) => unlisten());
  });

  const reachIcon = $derived(reach.level === "on" ? "public" : reach.level === "local" ? "wifi" : "cloud_off");

  // ---- iPhone: native Liquid Glass tab bar over an iOS-styled page ----

  const sendChrome = chromeSender((chrome) => api.setChrome(chrome));

  $effect(() => {
    if (!isIos()) return;
    sendChrome({
      view: app.view,
      badges: tabs
        .filter((tab) => badges[tab.id].n > 0)
        .map((tab) => ({ view: tab.id, count: compactCount(badges[tab.id].n), text: badgeText(badges[tab.id]) })),
      // Out of the way of the intro, the camera and the page's own dialogs.
      visible: !splashing() && !receive.scanning && !dialogOpen(),
      minimized: !page.extended,
    });
  });

  $effect(() => {
    if (!isIos()) return;
    const stop = listen<string>("ferry-tab", ({ payload }) => {
      const view = tabView(payload);
      if (!view) return;
      // The open tab, tapped again, goes back to its top, as iPhone tabs do.
      if (view === app.view) scroller?.scrollTo({ top: 0, behavior: scrollMotion() });
      else navigate(view);
    });
    return () => void stop.then((unlisten) => unlisten());
  });

  // WebKit on iOS shows :active (the buttons' press) only on pages that listen for touches.
  $effect(() => {
    if (!isIos()) return;
    const press = () => {};
    document.addEventListener("touchstart", press, { passive: true });
    return () => document.removeEventListener("touchstart", press);
  });

  // Dialogs behave as iOS sheets (swiped down, tapped around, slid away), and text follows
  // the iPhone's text size.
  $effect(() => {
    if (!isIos()) return;
    const sheets = installSheets();
    const textSize = followTextSize();
    return () => {
      sheets();
      textSize();
    };
  });

  const iosReachIcon = $derived(reach.level === "on" ? "globe" : reach.level === "local" ? "wifi" : "cloud-off");
</script>

<!-- Neon light streaks behind the glass, after the app icon's backdrop. -->
<svg class="backdrop" viewBox="0 0 1200 800" preserveAspectRatio="xMidYMid slice" aria-hidden="true">
  <defs>
    <filter id="glow" x="-20%" y="-20%" width="140%" height="140%">
      <feGaussianBlur stdDeviation="6" />
    </filter>
    <radialGradient id="haze" cx="78%" cy="18%" r="60%">
      <stop offset="0" stop-color="#ff2d95" stop-opacity="0.22" />
      <stop offset="1" stop-color="#ff2d95" stop-opacity="0" />
    </radialGradient>
    <radialGradient id="haze2" cx="10%" cy="95%" r="55%">
      <stop offset="0" stop-color="#7a1fd1" stop-opacity="0.18" />
      <stop offset="1" stop-color="#7a1fd1" stop-opacity="0" />
    </radialGradient>
  </defs>
  <rect width="1200" height="800" fill="url(#haze)" />
  <rect width="1200" height="800" fill="url(#haze2)" />
  <g fill="none" stroke="#ff2d95" stroke-linecap="round">
    <path d="M520 420 C 720 210, 980 150, 1260 170" stroke-width="7" opacity="0.5" filter="url(#glow)" />
    <path d="M520 420 C 720 210, 980 150, 1260 170" stroke-width="1.6" opacity="0.9" />
    <path d="M-60 690 C 220 560, 380 520, 640 560" stroke-width="6" opacity="0.32" filter="url(#glow)" />
    <path d="M-60 690 C 220 560, 380 520, 640 560" stroke-width="1.2" opacity="0.6" />
  </g>
</svg>

<svelte:window onkeydown={escapeHidesPanel} />

{#if app.showArtwork === true}
  <Scene mode={sceneMode} phone={narrow} panel={app.panel} />
{/if}

{#snippet railFab()}
  <Fab icon="note_add" label="Choose files" placement="rail" onclick={chooseFiles} />
{/snippet}

{#if isAndroid()}
  <div class="m3-shell" class:wide inert={splashing()}>
    {#if wide}
      <Navigation variant="rail" items={navItems} current={app.view} onselect={select} header={fab ? railFab : undefined}>
        {#snippet footer()}
          <span class="rail-reach" data-level={reach.level} title={reach.text}>
            <Icon name={reachIcon} />
            <span class="sr-only">{reach.text}</span>
          </span>
        {/snippet}
      </Navigation>
    {/if}
    <main
      class="m3-main"
      class:bare={!appBar}
      bind:this={scroller}
      onscroll={(e) => scrolled(e.currentTarget)}
    >
      {#if appBar}
        <TopAppBar
          title={tabs.find((t) => t.id === app.view)?.label ?? ""}
          scrolled={page.scrolled}
          collapsed={page.collapsed}
        >
          {#snippet actions()}
            {#if !wide}
              <button
                class="icon reach-button"
                data-level={reach.level}
                aria-label={reach.text}
                title={reach.text}
                onclick={() => toast(reach.text)}
              >
                <Icon name={reachIcon} />
              </button>
            {/if}
          {/snippet}
        </TopAppBar>
      {:else}
        <!-- No app bar: what scrolls up passes under the status bar, so a strip of the bar's
             colour comes in behind the status icons once it does, keeping them legible. -->
        <div class="status-scrim" class:scrolled={page.scrolled} aria-hidden="true"></div>
      {/if}
      <div class="m3-content" class:fab-room={app.view === "send" && !wide} class:panes={app.view !== "settings"}>
        {#if updates.info?.readyVersion && app.view !== "settings"}
          <div class="m3-update" role="status">
            <Icon name="download_done" />
            <span>Ferry {updates.info.readyVersion} is ready to install.</span>
            <button class="quiet" onclick={viewUpdate}>View</button>
          </div>
        {/if}
        {#if app.view === "send"}
          <SendView />
        {:else if app.view === "receive"}
          <ReceiveView />
        {:else}
          <SettingsView />
        {/if}
      </div>
    </main>
    {#if !wide && !keyboard}
      <Navigation variant="bar" items={navItems} current={app.view} onselect={select} />
    {/if}
    <!-- Outside the scrolling page: the predictive-back preview transforms that, which would
         otherwise carry a fixed button along with it. -->
    {#if fab && !wide && !keyboard}
      <Fab icon="note_add" label="Choose files" extended={page.extended} onclick={chooseFiles} />
    {/if}
  </div>
  <Snackbar aboveFab={fab && !wide} />
{:else if isIos()}
  <div class="ios-shell" inert={splashing()}>
    <!-- The navigation bar: clear over the page's top, then a blurred material with the tab's
         name once the page's own title has scrolled under it. -->
    <header class="ios-bar" class:scrolled={page.scrolled} class:collapsed={page.collapsed}>
      <span class="ios-bar-title" aria-hidden="true">{tabs.find((t) => t.id === app.view)?.label}</span>
      <button
        class="ios-reach"
        data-level={reach.level}
        aria-label={reach.text}
        onclick={() => toast(reach.text)}
      >
        <IosIcon name={iosReachIcon} size={17} />
      </button>
    </header>
    <main class="ios-main" bind:this={scroller} onscroll={(e) => scrolled(e.currentTarget)}>
      {#if updates.info?.readyVersion && app.view !== "settings"}
        <div class="update-banner" role="status">
          <span>Ferry {updates.info.readyVersion} is ready to install.</span>
          <button onclick={viewUpdate}>View update</button>
        </div>
      {/if}
      {#if app.view === "send"}
        <SendView />
      {:else if app.view === "receive"}
        <ReceiveView />
      {:else}
        <SettingsView />
      {/if}
    </main>
  </div>
  <!-- VoiceOver hears the words from these two regions, which stay mounted (a live region
       that comes and goes, or changes its role, isn't reliably announced): errors interrupt,
       the rest waits its turn. The toast itself is for the eyes. Each toast's words are new
       text, so the same message twice is heard twice. -->
  <div class="sr-only" role="status">
    {#key app.toast}{#if app.toast && !app.toast.error}<span>{app.toast.text}</span>{/if}{/key}
  </div>
  <div class="sr-only" role="alert">
    {#key app.toast}{#if app.toast?.error}<span>{app.toast.text}</span>{/if}{/key}
  </div>
  {#if app.toast}
    {#key app.toast}
      <div class="ios-toast" class:error={app.toast.error} aria-hidden="true">
        {app.toast.text}
      </div>
    {/key}
  {/if}
{:else}
<div
  class="shell"
  class:phone={isMobile()}
  class:panel={app.panel}
  class:over-art={narrow && app.showArtwork === true && sceneMode === "hero"}
  inert={splashing()}
>
  <nav class="glass" aria-label="Main">
    <div class="brand">
      <img src="/ferry-icon.png" alt="" width={app.panel ? 30 : 40} height={app.panel ? 30 : 40} />
      <span>Ferry</span>
    </div>

    <ul>
      {#each tabs as tab (tab.id)}
        <li>
          <button
            class="tab"
            class:active={app.view === tab.id}
            aria-current={app.view === tab.id ? "page" : undefined}
            title={badges[tab.id].n > 0 ? badgeText(badges[tab.id]) : undefined}
            onclick={() => navigate(tab.id)}
          >
            {tab.label}
            {#if badges[tab.id].n > 0}
              <span class="count" aria-hidden="true">{compactCount(badges[tab.id].n)}</span>
              <span class="sr-only">, {badgeText(badges[tab.id])}</span>
            {/if}
          </button>
        </li>
      {/each}
    </ul>

    <p class="reach" data-level={reach.level} title={app.status?.relayUrl ?? ""}>
      <span class="dot" aria-hidden="true"></span>
      {reach.text}
    </p>

    {#if app.panel}
      <button
        class="pin"
        class:on={app.pinned}
        aria-pressed={app.pinned}
        aria-label="Keep Ferry open"
        title={app.pinned
          ? "Ferry stays open. Click to let it hide when you click elsewhere."
          : "Keep Ferry open, e.g. to drag files in from Explorer"}
        onclick={() => setPinned(!app.pinned)}
      >
        <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true">
          <path
            d="M15 3l6 6-2.5.8-3.7 3.7.7 4.7-1.4 1.4-4.2-4.2L5 20l-1-1 4.6-4.9-4.2-4.2 1.4-1.4 4.7.7 3.7-3.7z"
            fill={app.pinned ? "currentColor" : "none"}
            stroke="currentColor"
            stroke-width="1.6"
            stroke-linejoin="round"
          />
        </svg>
      </button>
    {/if}
  </nav>

  <main>
    {#if updates.info?.readyVersion && app.view !== "settings"}
      <div class="update-banner glass" role="status">
        <span>Ferry {updates.info.readyVersion} is ready to install.</span>
        <button onclick={viewUpdate}>View update</button>
      </div>
    {/if}
    {#if app.view === "send"}
      <SendView />
    {:else if app.view === "receive"}
      <ReceiveView />
    {:else}
      <SettingsView />
    {/if}
  </main>
</div>

<!-- Outside the shell and above the splash: a toast raised while starting (an error, or a phone
     share taken in at launch) is seen and announced, not hidden behind the inert UI.
     Screen readers hear its words from these two regions, which stay mounted (a live region
     that comes and goes, or changes its role, isn't reliably announced): errors interrupt,
     the rest waits its turn. Each toast's words are new text, so the same message twice is
     heard twice. The toast itself is for the eyes. -->
<div class="sr-only" role="status">
  {#key app.toast}{#if app.toast && !app.toast.error}<span>{app.toast.text}</span>{/if}{/key}
</div>
<div class="sr-only" role="alert">
  {#key app.toast}{#if app.toast?.error}<span>{app.toast.text}</span>{/if}{/key}
</div>
{#if app.toast}
  <div class="toast glass" class:phone={isMobile()} class:error={app.toast.error} aria-hidden="true">
    {app.toast.text}
  </div>
{/if}
{/if}

{#if app.dragging}
  <!-- Shown while files are dragged over the window; the drop itself goes to Tauri. Screen
       readers get the same words from the live region below, so this copy is hidden from them. -->
  <div class="drop" class:artwork={app.showArtwork === true && !app.panel} transition:fade={{ duration: motion(150) }} aria-hidden="true">
    <div class="drop-words">
      <p class="drop-title">{drop.title}</p>
      <p class="muted">{drop.detail}</p>
    </div>
  </div>
{/if}

<!-- Always mounted: a live region added together with its text is often not announced. -->
<p class="sr-only" role="status">{app.dragging ? `${drop.title}. ${drop.detail}` : ""}</p>

{#if splashing()}
  <Splash artwork={app.showArtwork} phone={narrow} ready={app.ready} ondone={() => (app.introDone = true)} />
{/if}

<style>
  /* ---- Android (Material 3) shell ---- */
  .m3-shell {
    position: relative;
    z-index: 1;
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    grid-template-rows: minmax(0, 1fr) auto;
    height: 100%;
  }

  .m3-shell.wide {
    grid-template-columns: auto minmax(0, 1fr);
    grid-template-rows: minmax(0, 1fr);
  }

  .m3-main {
    /* Not the desktop shell's padding: the app bar spans the width; content pads itself. */
    padding: 0;
    overflow-y: auto;
    overscroll-behavior: contain;
    view-transition-name: m3-content;
  }

  .m3-content {
    padding: 4px calc(16px + env(safe-area-inset-right)) 24px calc(16px + env(safe-area-inset-left));
  }

  .wide .m3-content {
    padding: 8px calc(24px + env(safe-area-inset-right)) calc(24px + env(safe-area-inset-bottom)) 24px;
  }

  .status-scrim {
    position: sticky;
    z-index: 4;
    top: 0;
    height: env(safe-area-inset-top);
    margin-bottom: calc(-1 * env(safe-area-inset-top));
    background: transparent;
    transition: background-color var(--md-dur-medium) var(--md-ease-standard);
  }

  .status-scrim.scrolled {
    background: var(--md-sys-color-surface-container);
  }

  /* No app bar (a phone on its side): the content starts under the status bar. */
  .bare .m3-content {
    padding-top: calc(16px + env(safe-area-inset-top));
  }

  /* Expanded windows (M3: 840dp and up): Send and Receive in two panes, what you act on at
     the start and the list beside it. */
  @media (min-width: 840px) {
    .m3-content.panes {
      display: grid;
      grid-template-columns: minmax(0, 5fr) minmax(0, 7fr);
      column-gap: 32px;
      align-items: start;
    }

    .m3-content.panes > :global(*) {
      min-width: 0;
    }

    .m3-content.panes > .m3-update {
      grid-column: 1 / -1;
    }
  }

  /* Room under the last item for the floating button. */
  .m3-content.fab-room {
    padding-bottom: 96px;
  }

  .reach-button[data-level="on"],
  .rail-reach[data-level="on"] {
    color: var(--md-sys-color-primary);
  }

  .reach-button[data-level="local"],
  .rail-reach[data-level="local"] {
    color: var(--md-sys-color-tertiary);
  }

  .rail-reach {
    display: grid;
    place-items: center;
    color: var(--md-sys-color-on-surface-variant);
  }

  .m3-update {
    display: flex;
    align-items: center;
    gap: 12px;
    margin-bottom: 16px;
    padding: 8px 8px 8px 16px;
    border-radius: var(--md-shape-m);
    background: var(--md-sys-color-secondary-container);
    color: var(--md-sys-color-on-secondary-container);
    font-size: var(--t-sm);
  }

  .m3-update span {
    flex: 1;
  }

  /* The neon streaks stay, quieter behind M3's surfaces. */
  :global(.m3) .backdrop {
    opacity: 0.4;
  }

  /* Tab changes: M3's fade through. The old page fades out quickly; the new one fades in and
     settles from slightly smaller. Everything else (the bars) stays put. */
  :global(::view-transition-old(root)),
  :global(::view-transition-new(root)) {
    animation: none;
  }

  :global(::view-transition-old(m3-content)) {
    animation: 90ms cubic-bezier(0.4, 0, 1, 1) both m3-fade-out;
  }

  :global(::view-transition-new(m3-content)) {
    animation: 210ms cubic-bezier(0, 0, 0.2, 1) 90ms both m3-fade-in;
  }

  @keyframes -global-m3-fade-out {
    to {
      opacity: 0;
    }
  }

  @keyframes -global-m3-fade-in {
    from {
      opacity: 0;
      transform: scale(0.92);
    }
  }

  /* ---- iPhone (ios.css has the skin's tokens) ---- */
  /* The Send and Receive heroes carry the colour instead of the neon streaks. */
  :global(.ios) .backdrop {
    display: none;
  }

  .ios-shell {
    position: relative;
    z-index: 1;
    height: 100%;
  }

  .ios-main {
    height: 100%;
    overflow-y: auto;
    overscroll-behavior-y: contain;
    /* Under the clear navigation bar at the top, and clear of the floating tab bar below. */
    padding: calc(env(safe-area-inset-top) + var(--ios-bar-h)) calc(var(--ios-gutter) + env(safe-area-inset-right))
      calc(env(safe-area-inset-bottom) + var(--ios-tab-room)) calc(var(--ios-gutter) + env(safe-area-inset-left));
    view-transition-name: ios-content;
  }

  .ios-bar {
    position: fixed;
    top: 0;
    left: 0;
    right: 0;
    z-index: 5;
    display: grid;
    grid-template-columns: 1fr auto 1fr;
    align-items: center;
    height: calc(env(safe-area-inset-top) + var(--ios-bar-h));
    padding: env(safe-area-inset-top) calc(var(--ios-gutter) + env(safe-area-inset-right)) 0
      calc(var(--ios-gutter) + env(safe-area-inset-left));
    pointer-events: none;
  }

  /* iOS 26's scroll edge effect: the page blurs and darkens as it slides under the bar,
     fading out below it rather than ending at a line. */
  .ios-bar::before {
    content: "";
    position: absolute;
    inset: 0 0 -18px;
    z-index: -1;
    background: linear-gradient(to bottom, rgb(8 6 11 / 0.82), rgb(8 6 11 / 0.55) 70%, transparent);
    backdrop-filter: blur(16px) saturate(160%);
    -webkit-backdrop-filter: blur(16px) saturate(160%);
    mask-image: linear-gradient(to bottom, #000 calc(100% - 26px), transparent);
    -webkit-mask-image: linear-gradient(to bottom, #000 calc(100% - 26px), transparent);
    opacity: 0;
    transition: opacity 220ms ease;
  }

  .ios-bar.scrolled::before {
    opacity: 1;
  }

  .ios-bar-title {
    grid-column: 2;
    /* In the 44-point bar: it grows with the text size as far as titles do. */
    font-size: calc(17px * var(--ios-title));
    font-weight: 600;
    letter-spacing: -0.01em;
    opacity: 0;
    transform: translateY(6px);
    transition:
      opacity 200ms ease,
      transform 320ms var(--ios-spring);
  }

  .ios-bar.collapsed .ios-bar-title {
    opacity: 1;
    transform: none;
  }

  /* Reachability, as a small glass button: green from anywhere, gold on this network only.
     A 44pt target around a 36pt circle; the icon centred in it (not as an icon beside words,
     which ios.css lays out with a gap). */
  :global(.ios) .ios-reach {
    grid-column: 3;
    justify-self: end;
    position: relative;
    isolation: isolate;
    display: grid;
    place-items: center;
    gap: 0;
    width: 44px;
    min-width: 44px;
    height: 44px;
    min-height: 44px;
    margin-right: -4px;
    padding: 0;
    border-radius: 50%;
    background: transparent;
    pointer-events: auto;
    color: var(--ios-fg3);
  }

  .ios-reach::before {
    content: "";
    position: absolute;
    inset: 4px;
    z-index: -1;
    border-radius: 50%;
    background: rgb(255 255 255 / 0.1);
    box-shadow:
      inset 0 0 0 0.5px rgb(255 255 255 / 0.18),
      inset 0 1px 0 rgb(255 255 255 / 0.1);
    backdrop-filter: blur(16px) saturate(170%);
    -webkit-backdrop-filter: blur(16px) saturate(170%);
  }

  .ios-reach :global(.ios-icon) {
    display: block;
  }

  .ios-reach[data-level="on"] {
    color: var(--ios-ok);
  }

  .ios-reach[data-level="local"] {
    color: var(--ios-warn);
  }

  .ios-toast {
    position: fixed;
    left: 50%;
    bottom: calc(env(safe-area-inset-bottom) + var(--ios-tab-room) - 8px);
    /* Over the startup splash (10), so a notice raised while it plays is seen. */
    z-index: 11;
    width: max-content;
    max-width: calc(100% - 2 * var(--ios-gutter));
    padding: 12px 18px;
    border-radius: 22px;
    background: rgb(44 36 48 / 0.78);
    border: 0.5px solid rgb(255 255 255 / 0.14);
    box-shadow: 0 12px 32px -12px rgb(0 0 0 / 0.8);
    backdrop-filter: blur(24px) saturate(180%);
    -webkit-backdrop-filter: blur(24px) saturate(180%);
    font-size: var(--t-sm);
    font-weight: 600;
    line-height: 1.35;
    text-align: center;
    transform: translateX(-50%);
    animation: ios-toast-in 520ms var(--ios-spring) both;
  }

  .ios-toast.error {
    color: #ffd0d8;
    background: rgb(90 22 40 / 0.8);
  }

  @keyframes ios-toast-in {
    from {
      opacity: 0;
      transform: translateX(-50%) translateY(16px) scale(0.94);
    }
  }

  .ios-main .update-banner {
    border-radius: var(--ios-r-l);
    background: var(--ios-s1);
    border: 1px solid var(--ios-sep);
  }

  /* ---- Desktop, tray panel and iPhone ---- */
  .backdrop {
    position: fixed;
    inset: 0;
    width: 100%;
    height: 100%;
    z-index: 0;
    pointer-events: none;
  }

  .shell {
    position: relative;
    z-index: 1;
    display: grid;
    grid-template-columns: 210px 1fr;
    height: 100%;
  }

  nav {
    display: flex;
    flex-direction: column;
    gap: 1.6rem;
    padding: 1.25rem 0.9rem;
    border-width: 0 1px 0 0;
    border-radius: 0;
    box-shadow: inset -1px 0 0 rgb(255 255 255 / 0.03);
  }

  .brand {
    display: flex;
    align-items: center;
    gap: 0.65rem;
    padding: 0 0.4rem;
    font-size: var(--t-lg);
    font-weight: 800;
    letter-spacing: -0.02em;
    font-variation-settings: "MONO" 0, "CASL" 1;
  }

  .brand img {
    border-radius: 11px;
    box-shadow: 0 0 0 1px rgb(255 45 149 / 0.45), 0 0 18px -2px var(--magenta-glow);
  }

  ul {
    list-style: none;
    margin: 0;
    padding: 0;
    display: grid;
    gap: 0.2rem;
  }

  .tab {
    width: 100%;
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 0.6rem;
    text-align: left;
    border: 1px solid transparent;
    background: transparent;
    font-size: var(--t-md);
    font-weight: 600;
    padding: 0.55rem 0.7rem;
    color: var(--ink-soft);
  }

  .tab:hover:not(:disabled) {
    color: var(--ink);
    background: var(--glass);
    border-color: transparent;
  }

  .tab.active {
    color: var(--ink);
    background: linear-gradient(90deg, var(--magenta-soft), transparent);
    border-color: rgb(255 45 149 / 0.25);
    box-shadow: inset 3px 0 0 var(--magenta), -6px 0 18px -10px var(--magenta-glow);
  }

  .count {
    flex: none;
    min-width: 1.4rem;
    line-height: 1.5;
    font-variant-numeric: tabular-nums;
    text-align: center;
    font-size: var(--t-xs);
    font-variation-settings: var(--mono);
    color: var(--ink);
    background: rgb(255 45 149 / 0.25);
    border-radius: 999px;
    padding: 0 0.4rem;
  }

  .reach {
    margin-top: auto;
    display: flex;
    gap: 0.55rem;
    align-items: baseline;
    padding: 0 0.4rem;
    font-size: var(--t-xs);
    color: var(--ink-soft);
  }

  .dot {
    flex: none;
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--ink-faint);
    transform: translateY(-1px);
  }

  .reach[data-level="on"] .dot {
    background: var(--magenta);
    box-shadow: 0 0 10px var(--magenta);
  }

  .reach[data-level="local"] .dot {
    background: var(--relay);
  }

  main {
    overflow-y: auto;
    padding: 2.2rem 2.6rem 3rem;
  }

  .update-banner {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 0.75rem;
    padding: 0.6rem 0.9rem;
    margin-bottom: 1rem;
    font-size: var(--t-sm);
  }

  /* Under the scene (which lights up above it) and over everything else. */
  .drop {
    position: fixed;
    inset: 0;
    z-index: 2;
    display: grid;
    place-items: center;
    pointer-events: none;
    padding-left: 210px;
    background: radial-gradient(circle at 40% 45%, rgb(255 45 149 / 0.14), transparent 60%), rgb(8 6 11 / 0.86);
    backdrop-filter: blur(12px);
    -webkit-backdrop-filter: blur(12px);
  }

  .drop::before {
    content: "";
    position: absolute;
    inset: 14px;
    border: 2px dashed rgb(255 45 149 / 0.7);
    border-radius: 18px;
  }

  /* With the scene on the right, the words centre in the space left of her. */
  .drop.artwork {
    padding-right: min(56.3vh, 60vw);
  }

  .drop-words {
    display: grid;
    gap: 0.5rem;
    max-width: 26em;
    margin: 0 1rem;
    padding: 1.3rem 1.6rem;
    text-align: center;
    /* Readable on its own, even where the backdrop blur isn't available. */
    background: rgb(8 6 11 / 0.82);
    border: 1px solid rgb(255 45 149 / 0.3);
    border-radius: 16px;
    box-shadow: 0 0 40px -12px var(--magenta-glow);
  }

  .drop-title {
    font-size: var(--t-2xl);
    font-weight: 780;
    letter-spacing: -0.025em;
    line-height: 1.15;
    text-shadow: 0 0 24px var(--magenta-glow);
  }

  @media (max-width: 820px) {
    .drop {
      padding-left: 0;
    }
  }

  .toast {
    position: fixed;
    z-index: 11;
    bottom: 1.25rem;
    left: 50%;
    transform: translateX(-50%);
    padding: 0.65rem 1.1rem;
    border-radius: 12px;
    font-size: var(--t-sm);
    max-width: min(560px, 90vw);
    border-color: rgb(255 45 149 / 0.35);
  }

  .toast.error {
    border-color: rgb(255 107 107 / 0.6);
    color: #ffd9d9;
  }

  /* Phones: content on top and tabs along the bottom, within reach of a thumb, both clear of
     the status bar and the gesture bar (the app draws edge to edge). */
  .shell.phone {
    grid-template-columns: 1fr;
    grid-template-rows: 1fr auto;
  }

  .shell.phone nav {
    order: 2;
    flex-direction: row;
    gap: 0;
    padding: 0.4rem 0.75rem calc(0.4rem + env(safe-area-inset-bottom));
    border-width: 1px 0 0 0;
  }

  .shell.phone .brand,
  .shell.phone .reach {
    display: none;
  }

  .shell.phone ul {
    display: flex;
    flex: 1;
    gap: 0.4rem;
  }

  .shell.phone li {
    flex: 1;
  }

  .shell.phone .tab {
    justify-content: center;
    min-height: 3rem;
  }

  .shell.phone .tab.active {
    background: var(--magenta-soft);
    box-shadow: inset 0 2px 0 var(--magenta);
  }

  .shell.phone main {
    padding: calc(1.25rem + env(safe-area-inset-top)) 1rem 1.5rem;
  }

  /* A backdrop for the status bar, so scrolled content doesn't run under its icons. */
  .shell.phone::before {
    content: "";
    position: fixed;
    inset: 0 0 auto;
    height: env(safe-area-inset-top);
    z-index: 3;
    background: rgb(8 6 11 / 0.82);
    backdrop-filter: var(--blur);
    -webkit-backdrop-filter: var(--blur);
    pointer-events: none;
  }

  .shell.phone :global(h1) {
    font-size: var(--t-xl);
  }

  .toast.phone {
    bottom: calc(5rem + env(safe-area-inset-bottom));
  }

  /* On phone-shaped screens the mascot sits behind the words of an empty screen; a soft dark
     halo keeps them readable over her. Only then: content brings its own glass and paper. */
  .shell.over-art main {
    text-shadow:
      0 0 10px rgb(8 6 11 / 0.9),
      0 1px 3px rgb(8 6 11 / 0.8);
  }

  /* The Windows tray panel: a header like a tray flyout's (brand, reachability, pin) over a row
     of tabs, then the content. It is narrow, so this follows the narrow layout below. */
  .shell.panel nav.glass {
    display: grid;
    grid-template-columns: auto 1fr auto;
    grid-template-areas:
      "brand reach pin"
      "tabs tabs tabs";
    align-items: center;
    gap: 0.6rem 0.75rem;
    padding: 0.7rem 0.75rem 0.55rem;
    border-width: 0 0 1px 0;
  }

  .shell.panel .brand {
    grid-area: brand;
    padding: 0;
    font-size: var(--t-md);
  }

  .shell.panel .brand img {
    border-radius: 8px;
  }

  .shell.panel .brand span {
    display: inline;
  }

  .shell.panel ul {
    grid-area: tabs;
    display: flex;
    gap: 0.3rem;
  }

  .shell.panel li {
    flex: 1;
  }

  .shell.panel .tab {
    justify-content: center;
    padding: 0.45rem 0.5rem;
  }

  .shell.panel .tab.active {
    background: var(--magenta-soft);
    box-shadow: inset 0 -2px 0 var(--magenta);
  }

  .shell.panel .reach {
    grid-area: reach;
    justify-self: end;
    margin: 0;
    padding: 0;
    min-width: 0;
    white-space: nowrap;
  }

  .pin {
    grid-area: pin;
    display: grid;
    place-items: center;
    width: 2rem;
    height: 2rem;
    padding: 0;
    border-color: transparent;
    background: transparent;
    color: var(--ink-soft);
  }

  .pin:hover:not(:disabled) {
    color: var(--ink);
    background: var(--glass);
    border-color: transparent;
  }

  .pin.on {
    color: var(--magenta);
    background: var(--magenta-soft);
    border-color: rgb(255 45 149 / 0.3);
  }

  .shell.panel main {
    padding: 1.1rem 1rem 1.5rem;
  }

  .shell.panel :global(h1) {
    font-size: var(--t-xl);
  }

  @media (max-width: 820px) {
    .shell {
      grid-template-columns: 1fr;
      grid-template-rows: auto 1fr;
    }
    nav {
      flex-direction: row;
      align-items: center;
      padding: 0.6rem 1rem;
      border-width: 0 0 1px 0;
    }
    .brand span {
      display: none;
    }
    ul {
      display: flex;
    }
    .reach {
      margin: 0 0 0 auto;
    }
    main {
      padding: 1.5rem 1rem 2rem;
    }
  }
</style>
