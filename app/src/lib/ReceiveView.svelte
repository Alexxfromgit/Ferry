<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  import { pauseOffscreen } from "./ios/hero";
  import { onMount } from "svelte";
  import { open } from "./dialogs";
  import { api, message } from "./api";
  import { bytes, exactCount, plural } from "./format";
  import {
    activeDownloadCount,
    app,
    checkLink,
    clearPreview,
    isAndroid,
    isIos,
    isMobile,
    openTicket,
    receive,
    splashing,
    startDownload,
  } from "./store.svelte";
  import DownloadRow from "./DownloadRow.svelte";
  import { slide } from "svelte/transition";
  import { onBack } from "./back.svelte";
  import { motion } from "./motion";
  import Icon from "./m3/Icon.svelte";
  import IosIcon from "./ios/Icon.svelte";

  /** The hero's aurora pauses out of sight (iPhone only; elsewhere there is none). */
  const heroMotion = (node: HTMLElement) => (isIos() ? pauseOffscreen(node) : undefined);

  let settingsDir = $state("");

  onMount(() => {
    api.getSettings().then((s) => (settingsDir = s.downloadDir));
  });

  /** Scan a share QR code with the phone camera, then check the link it holds. The camera
   *  covers the page meanwhile (the iPhone's tab bar steps aside for it). */
  async function scanQr() {
    if (receive.scanning) return;
    receive.scanning = true;
    // Whether the flag is still this call's: it lets go once the camera closes, and a scan
    // started while this one's link is checked must keep it.
    let camera = true;
    try {
      const { Format, checkPermissions, requestPermissions, scan } = await import(
        "@tauri-apps/plugin-barcode-scanner"
      );
      let permission = await checkPermissions();
      if (permission !== "granted" && permission !== "denied") permission = await requestPermissions();
      if (permission !== "granted") {
        receive.problem = {
          title: "Ferry can't use the camera.",
          detail: "Allow camera access for Ferry in your phone's settings, or paste the link instead.",
        };
        return;
      }
      const result = await scan({ windowed: false, formats: [Format.QRCode] });
      // The camera is gone: the page (and the iPhone's tab bar) is back while the link is
      // checked, which shows on its own.
      camera = false;
      receive.scanning = false;
      receive.link = result.content;
      await checkLink(result.content);
    } catch (err) {
      // Backing out of the scanner is not an error worth showing.
      if (!/cancel/i.test(message(err))) receive.problem = { title: "Couldn't scan the code.", detail: message(err) };
    } finally {
      if (camera) receive.scanning = false;
    }
  }

  async function openTicketFile() {
    try {
      // Phone pickers don't know the .ferry extension, so they offer every file.
      const filters = isMobile() ? [] : [{ name: "Ferry ticket", extensions: ["ferry"] }];
      const path = await open({ filters });
      if (typeof path === "string") await openTicket(path);
    } catch (err) {
      receive.problem = { title: "Couldn't open the ticket file.", detail: message(err) };
    }
  }

  /** Open a share whose sender asks for a password. */
  function unlock(event: SubmitEvent & { currentTarget: HTMLFormElement }) {
    event.preventDefault();
    if (receive.checking || !receive.lockedLink) return;
    const password = new FormData(event.currentTarget).get("password");
    event.currentTarget.reset();
    if (typeof password === "string" && password) void checkLink(receive.lockedLink, password);
  }

  // The password field takes focus when it appears. A locked share opened at launch
  // mounts it behind the startup splash, where the UI is inert and focus can't land, so it
  // waits for the splash to go.
  let passwordInput = $state<HTMLInputElement | null>(null);
  $effect(() => {
    if (passwordInput && !splashing()) passwordInput.focus();
  });

  async function chooseDest() {
    const dir = await open({ directory: true, defaultPath: receive.dest ?? settingsDir });
    if (typeof dir === "string") receive.dest = dir;
  }

  const shown = $derived(receive.preview ? receive.preview.files.slice(0, 8) : []);

  /** Android: what's open below the link (a preview, a password prompt, a problem) closes with
   *  Back, the card following the gesture. */
  // One reference each: the cards come and go on their own, and a shared one would be cleared
  // by whichever unmounted last.
  let unlockCard = $state<HTMLElement | null>(null);
  let problemCard = $state<HTMLElement | null>(null);
  let previewCard = $state<HTMLElement | null>(null);
  const cardOpen = $derived(!!(receive.preview || receive.lockedLink || receive.problem));
  $effect(() => {
    if (cardOpen && isAndroid()) return onBack(clearPreview, () => previewCard ?? unlockCard ?? problemCard);
  });

  const listMotion = $derived(isMobile() ? motion(300) : 0);
</script>

<section class="intake" class:ios-hero={isIos()} use:heroMotion aria-label="Open a ticket">
  <h1>Receive files someone sent you</h1>
  <p class="muted lede">
    {isMobile()
      ? "Scan the QR code on the sender's screen, paste the link you were sent, or open the ticket file."
      : "Paste the Ferry link you were sent, or open the ticket file."}
  </p>

  {#if isMobile()}
    <button class="primary scan" onclick={scanQr} disabled={receive.scanning || receive.checking}>
      {#if isAndroid()}<Icon name="qr_code_scanner" />{/if}
      {#if isIos()}<IosIcon name="scan-qr-code" />{/if}
      {receive.scanning ? "Opening camera…" : "Scan QR code"}
    </button>
  {/if}

  <form
    class="paste"
    onsubmit={(e) => {
      e.preventDefault();
      void checkLink(receive.link);
    }}
  >
    <!-- The field and what Android draws around it; on computers this box lays out as if it
         weren't there (display: contents). -->
    <div class="field">
      {#if isAndroid()}<span class="field-icon"><Icon name="link" /></span>{/if}
      <!-- The keyboard: no capitals or corrections in a link, and its action key checks it. -->
      <input
        id="link"
        type="text"
        class="code"
        placeholder="Paste a Ferry link"
        bind:value={receive.link}
        spellcheck="false"
        autocomplete="off"
        autocapitalize="off"
        autocorrect="off"
        inputmode="url"
        enterkeyhint="go"
      />
      <!-- After the input, so Android's outlined field can float it into the outline's notch. -->
      <label class="sr link-label" for="link">Ferry link</label>
      {#if isAndroid()}
        <fieldset class="outline" aria-hidden="true"><legend><span>Ferry link</span></legend></fieldset>
      {/if}
    </div>
    <button class:primary={!receive.preview && !isIos()} type="submit" disabled={receive.checking || !receive.link.trim()}>
      Check link
    </button>
    <button
      type="button"
      class:quiet={isAndroid()}
      onclick={openTicketFile}
      disabled={receive.checking || receive.openingTicket}
    >
      {#if isAndroid()}<Icon name="folder_open" size={18} />{/if}
      {#if isIos()}<IosIcon name="ticket" />{/if}
      Open ticket file
    </button>
  </form>

  {#if receive.lockedLink}
    {#key receive.lockedLink}
      <form class="unlock glass" onsubmit={unlock} bind:this={unlockCard}>
        {#if isAndroid()}<span class="card-icon"><Icon name="lock" /></span>{/if}
        {#if isIos()}<span class="ios-tile"><IosIcon name="lock" size={18} /></span>{/if}
        <label for="share-password">This share is protected. Enter the password the sender gave you.</label>
        <div class="paste">
          <input
            id="share-password"
            name="password"
            type="password"
            autocomplete="off"
            enterkeyhint="go"
            bind:this={passwordInput}
            required
          />
          <button class="primary" type="submit" disabled={receive.checking}>Open share</button>
          <button class="quiet" type="button" onclick={clearPreview}>Cancel</button>
        </div>
      </form>
    {/key}
  {/if}

  {#if receive.checking}
    <p class="muted status" aria-live="polite">Contacting the sender…</p>
  {:else if receive.openingTicket}
    <p class="muted status" aria-live="polite">Opening ticket…</p>
  {:else if receive.problem}
    <div class="problem glass" role="alert" bind:this={problemCard}>
      <p><strong>{receive.problem.title}</strong></p>
      <p class="muted">{receive.problem.detail}</p>
    </div>
  {/if}

  {#if receive.preview}
    {@const preview = receive.preview}
    <div class="preview glass" bind:this={previewCard} transition:slide={{ duration: listMotion }}>
      <header>
        <h2>{preview.name}</h2>
        <span>{bytes(preview.totalSize)}</span>
      </header>
      <ul class="files">
        {#each shown as f, i (i)}
          <li><span class="code name">{f.name}</span><span class="muted">{bytes(f.size)}</span></li>
        {/each}
        {#if preview.fileCount > shown.length}
          <li class="muted">and {plural(preview.fileCount - shown.length, "more file")}</li>
        {/if}
      </ul>
      {#if !isMobile()}
        <div class="dest">
          <span class="muted">Save to</span>
          <span class="code path" title={receive.dest ?? settingsDir}>{receive.dest ?? settingsDir}</span>
          <button class="quiet" onclick={chooseDest}>Change</button>
        </div>
      {/if}
      <div class="go">
        <button class="primary" onclick={startDownload} disabled={receive.starting}>
          {receive.starting ? "Starting…" : "Download"}
        </button>
        <button class="quiet" onclick={clearPreview}>Cancel</button>
        {#if preview.connection}
          <span class="muted conn">
            {preview.connection === "direct" ? "Direct connection to the sender" : "Connected through a relay"}
          </span>
        {/if}
      </div>
    </div>
  {/if}
</section>

<section aria-label="Downloads">
  <h2>
    Downloads
    {#if activeDownloadCount() > 0}<span class="h-count">{exactCount(activeDownloadCount())} in progress</span>{/if}
  </h2>
  {#if app.downloads.length === 0}
    <p class="muted">Files you receive appear here, with their progress.</p>
  {:else}
    <ul class="downloads glass">
      {#each app.downloads as d (d.id)}
        <DownloadRow download={d} motion={listMotion} />
      {/each}
    </ul>
  {/if}
</section>

<style>
  /* ---- iPhone: opening a ticket is the hero's; the downloads follow as a grouped list ---- */
  :global(.ios) .lede {
    margin: 8px 0 20px;
    font-size: var(--t-sm);
  }

  :global(.ios) .scan {
    margin-bottom: 12px;
  }

  :global(.ios) .paste {
    flex-wrap: wrap;
    gap: 10px;
  }

  :global(.ios) .paste input {
    flex-basis: 100%;
  }

  :global(.ios) .paste button {
    flex: 1;
  }

  :global(.ios) .unlock,
  :global(.ios) .problem,
  :global(.ios) .preview {
    margin-top: 14px;
    padding: 16px;
    border-radius: var(--ios-r-l);
  }

  :global(.ios) .problem {
    box-shadow: inset 3px 0 0 var(--ios-bad);
  }

  :global(.ios) .preview header {
    font-family: var(--display);
    font-size: var(--t-md);
    font-weight: 750;
  }

  :global(.ios) .preview header > :last-child {
    font-variant-numeric: tabular-nums;
    color: var(--hero-fg2);
  }

  :global(.ios) .go {
    flex-wrap: wrap;
    gap: 10px;
    margin-top: 4px;
  }

  :global(.ios) .go .primary {
    flex: 1;
  }

  :global(.ios) .conn {
    flex-basis: 100%;
    margin-left: 0;
  }

  :global(.ios) h2 {
    margin-bottom: 12px;
  }

  :global(.ios) .downloads {
    padding: 0 16px;
    border-radius: var(--ios-r-l);
  }

  /* ---- Android ---- */
  :global(.m3) .scan {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 12px;
    min-height: 56px;
    margin-bottom: 16px;
    border-radius: var(--md-shape-l);
    background: var(--md-sys-color-primary-container);
    color: var(--md-sys-color-on-primary-container);
    font-size: 1rem;
  }

  :global(.m3) .scan:hover:not(:disabled) {
    background-color: var(--md-sys-color-primary-container);
  }

  :global(.m3) .paste {
    position: relative;
    flex-wrap: wrap;
    gap: 8px;
  }

  /* The link field takes the row, its icon inside; the buttons share the row below. */
  :global(.m3) .paste input {
    flex-basis: 100%;
  }

  /* The link field: M3's outlined text field, its label floated into a notch in the outline.
     The outline is a fieldset whose legend (the label's words, unseen) cuts the notch, so the
     gap stays see-through over the page behind. */
  .field {
    display: contents;
  }

  /* Android: the field is its own box, so the outline and label follow the input's height,
     which grows with the phone's font size. */
  :global(.m3) .field {
    display: block;
    position: relative;
    flex-basis: 100%;
  }

  :global(.m3) .field input {
    width: 100%;
  }

  :global(.m3) #link {
    padding-left: 52px;
    border-color: transparent;
  }

  :global(.m3) #link:focus {
    border-color: transparent;
    box-shadow: none;
  }

  .outline {
    position: absolute;
    inset: -5px 0 0;
    margin: 0;
    padding: 0 8px;
    border: 1px solid var(--md-sys-color-outline);
    border-radius: var(--md-shape-xs);
    pointer-events: none;
    transition: border-color var(--md-dur-short) linear;
  }

  .outline legend {
    display: block;
    width: auto;
    max-width: 100%;
    height: 11px;
    padding: 0;
    font-size: 12px;
    line-height: 1.33;
    white-space: nowrap;
    visibility: hidden;
  }

  .outline legend span {
    padding: 0 4px;
  }

  :global(.m3) .link-label {
    top: 0;
    left: 8px;
    width: auto;
    height: auto;
    overflow: visible;
    clip: auto;
    padding: 0 4px;
    transform: translateY(-50%);
    font-size: 12px;
    line-height: 1.33;
    white-space: nowrap;
    color: var(--md-sys-color-on-surface-variant);
    pointer-events: none;
  }

  :global(.m3) .paste:has(#link:focus) .outline {
    border-width: 2px;
    border-color: var(--md-sys-color-primary);
  }

  :global(.m3) .paste:has(#link:focus) .link-label {
    color: var(--md-sys-color-primary);
  }

  .field-icon {
    position: absolute;
    z-index: 1;
    left: 16px;
    top: 50%;
    display: grid;
    transform: translateY(-50%);
    color: var(--md-sys-color-on-surface-variant);
    pointer-events: none;
  }

  :global(.m3) .unlock,
  :global(.m3) .problem,
  :global(.m3) .preview {
    border: none;
    border-radius: var(--md-shape-l);
    padding: 16px;
  }

  :global(.m3) .unlock {
    background: var(--md-sys-color-surface-container);
  }

  .card-icon {
    color: var(--md-sys-color-primary);
  }

  :global(.m3) .problem {
    background: var(--md-sys-color-error-container);
    color: var(--md-sys-color-on-error-container);
    box-shadow: none;
  }

  :global(.m3) .problem .muted {
    color: inherit;
    opacity: 0.85;
  }

  /* The preview: an elevated card, the one thing on the screen to act on. */
  :global(.m3) .preview {
    background: var(--md-sys-color-surface-container-high);
    box-shadow: var(--md-elev-1);
  }

  :global(.m3) .preview .go {
    flex-wrap: wrap;
    margin-top: 12px;
  }

  :global(.m3) .preview .conn {
    flex-basis: 100%;
    margin: 4px 0 0;
  }

  :global(.m3) .downloads {
    padding: 4px 16px;
    border-radius: var(--md-shape-l);
  }

  /* ---- Everywhere ---- */
  .intake {
    max-width: 740px;
    margin-bottom: 2.75rem;
  }

  .lede {
    margin: 0.6rem 0 1.25rem;
  }

  .paste {
    display: flex;
    gap: 0.5rem;
  }

  .scan {
    width: 100%;
    min-height: 3.25rem;
    margin-bottom: 0.75rem;
    font-size: 1.05rem;
  }

  .paste input {
    flex: 1;
    min-width: 0;
  }

  .paste button {
    flex: none;
  }

  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip: rect(0 0 0 0);
  }

  .status {
    margin-top: 1rem;
  }

  .unlock {
    display: grid;
    gap: 0.6rem;
    margin-top: 1rem;
    padding: 0.85rem 1.1rem;
    border-radius: 12px;
    overflow-wrap: anywhere;
  }

  .problem {
    margin-top: 1rem;
    padding: 0.85rem 1.1rem;
    border-radius: 12px;
    border-color: rgb(255 107 107 / 0.45);
    box-shadow: inset 3px 0 0 var(--danger);
    display: grid;
    gap: 0.25rem;
  }

  .preview {
    margin-top: 1.25rem;
    padding: 1.15rem 1.4rem;
    border-radius: 14px;
    border-color: rgb(255 45 149 / 0.3);
  }

  .preview header {
    display: flex;
    justify-content: space-between;
    align-items: baseline;
    gap: 1rem;
    font-weight: 650;
  }

  .files {
    list-style: none;
    margin: 0.8rem 0;
    padding: 0;
    display: grid;
    /* Long names are cut short; without this the column grows to the longest name and pushes
       the sizes past the card's edge. */
    grid-template-columns: minmax(0, 1fr);
    gap: 0.25rem;
    font-size: var(--t-sm);
  }

  .files li {
    display: flex;
    justify-content: space-between;
    gap: 1rem;
  }

  .files li > :last-child {
    flex: none;
  }

  .name,
  .path {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    min-width: 0;
  }

  .dest {
    display: flex;
    align-items: baseline;
    gap: 0.6rem;
    padding: 0.65rem 0;
    border-top: 1px solid var(--glass-edge);
    font-size: var(--t-sm);
  }

  .dest .path {
    flex: 1;
  }

  .go {
    display: flex;
    align-items: center;
    gap: 0.5rem;
    margin-top: 0.4rem;
  }

  .conn {
    margin-left: auto;
    font-size: var(--t-xs);
  }

  h2 {
    margin-bottom: 1rem;
  }

  .downloads {
    list-style: none;
    margin: 0;
    padding: 0.2rem 1.2rem;
    max-width: 800px;
    border-radius: 14px;
  }

  @media (max-width: 640px) {
    .paste {
      flex-wrap: wrap;
    }
    .paste input {
      flex-basis: 100%;
    }
  }
</style>
