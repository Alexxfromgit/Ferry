<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  import { backdropClick } from "./ios/sheet";
  import { onMount } from "svelte";
  import { writeText } from "@tauri-apps/plugin-clipboard-manager";
  import { open } from "./dialogs";
  import { api, message } from "./api";
  import { app, isIos, isMobile, isPanelStyle, setDeveloper, toast } from "./store.svelte";
  import {
    canUpdate as updatable,
    checkForUpdates,
    restartToUpdate,
    setAutoCheck,
    transferring,
    updates,
  } from "./updates.svelte";
  import type { Settings } from "./types";
  import IosIcon from "./ios/Icon.svelte";
  import type { IconName } from "./ios/icons.generated";

  let settings = $state<Settings | null>(null);
  let relayMode = $state<"default" | "custom" | "disabled">("default");
  let relayUrl = $state("");
  /** True while the saved connection settings differ from the ones Ferry is running with. Asked
   * from the running node, so leaving Settings and coming back keeps the warning. */
  let restartNeeded = $state(false);
  const canUpdate = $derived(updatable(updates.info));
  /** Only Windows can open Ferry as a tray panel. */
  const hasPanel = $derived(app.info?.platform === "windows" && !isMobile());

  const panelSizes = [
    { id: "compact", label: "Compact", hint: "420 × 680, for most screens." },
    { id: "roomy", label: "Roomy", hint: "480 × 720, a little more room for tickets and downloads." },
    { id: "fit", label: "Fit to screen height", hint: "As tall as the space above the taskbar allows." },
  ] as const;

  /** The settings as last saved, so a save that fails can put the controls back. */
  let saved: Settings | null = null;

  onMount(() => {
    api.restartNeeded().then((needed) => (restartNeeded = needed), () => {});
    api.getSettings().then((s) => {
      settings = s;
      saved = s;
      relayMode = s.relay.mode;
      relayUrl = s.relay.mode === "custom" ? s.relay.url : "";
    });
  });

  async function persist() {
    if (!settings) return;
    const next: Settings = {
      ...settings,
      relay:
        relayMode === "custom" ? { mode: "custom", url: relayUrl.trim() } : { mode: relayMode },
      // Hiding the IP address needs relays.
      hideIp: relayMode !== "disabled" && settings.hideIp,
    };
    try {
      restartNeeded = await api.setSettings(next);
      settings = next;
      saved = next;
      app.showArtwork = next.showArtwork;
      if (app.info) app.panel = isPanelStyle(app.info, next.windowStyle);
      toast("Settings saved");
    } catch (err) {
      // The controls changed before the save; show what Ferry still uses. The relay fields
      // keep what was typed, so it can be corrected.
      if (saved) settings = { ...saved };
      toast(message(err), true);
    }
  }

  async function chooseDownloadDir() {
    if (!settings) return;
    const dir = await open({ directory: true, defaultPath: settings.downloadDir });
    if (typeof dir === "string") {
      settings.downloadDir = dir;
      await persist();
    }
  }

  async function openLink(open: () => Promise<void>) {
    try {
      await open();
    } catch (err) {
      toast(message(err), true);
    }
  }

  /** Taps on the version badge: seven turn the developer options on, as on Android. */
  const UNLOCK_TAPS = 7;
  let versionTaps = 0;
  function tapVersion() {
    if (app.developer) return;
    versionTaps += 1;
    if (versionTaps >= UNLOCK_TAPS) {
      versionTaps = 0;
      setDeveloper(true);
      toast("Developer options are on");
    }
  }

  let relayGuide = $state<HTMLDialogElement | null>(null);
  let guideTitle = $state<HTMLHeadingElement | null>(null);

  /** Opens at the top: focus goes to the title, not the buttons at the bottom. */
  function openRelayGuide() {
    relayGuide?.showModal();
    guideTitle?.focus();
    relayGuide?.scrollTo(0, 0);
  }
  let resetDialog = $state<HTMLDialogElement | null>(null);
  let resetting = $state(false);

  async function resetDeviceId() {
    resetting = true;
    try {
      const restarting = await api.resetDeviceId();
      resetDialog?.close();
      if (restarting) toast("Restarting Ferry with a new device ID…");
      else app.deviceIdReset = true;
    } catch (err) {
      toast(message(err), true);
    } finally {
      resetting = false;
    }
  }

  async function copyId() {
    if (app.status) {
      await writeText(app.status.nodeId);
      toast("Device ID copied");
    }
  }
</script>

{#snippet tile(name: IconName)}
  {#if isIos()}<span class="ios-tile"><IosIcon {name} size={18} /></span>{/if}
{/snippet}

<h1>Settings</h1>

<div class="groups">
  {#if settings}
    <section class="glass card">
      <h2>{@render tile("download")}Downloads</h2>
      {#if isMobile()}
        <p class="muted hint">
          {#if app.info?.platform === "ios"}
            Received files are saved in the Files app, under <span class="code">On My iPhone › Ferry</span>, where
            other apps can open them too.
          {:else}
            Received files are saved to <span class="code">Downloads/Ferry</span>, where your Files app and other apps
            can find them.
          {/if}
        </p>
      {:else}
        <div class="field">
          <span class="label">Save received files to</span>
          <div class="value">
            <span class="code path" title={settings.downloadDir}>{settings.downloadDir}</span>
            <button onclick={chooseDownloadDir}>Change</button>
          </div>
        </div>
      {/if}
    </section>

    {#if !isMobile()}
      <section class="glass card">
        <h2>Window</h2>
        <div class="window-groups">
          {#if hasPanel}
            <fieldset>
              <legend class="label">Open Ferry as</legend>
              <label class="radio">
                <input type="radio" name="window-style" value="panel" bind:group={settings.windowStyle} onchange={persist} />
                <span>
                  Tray panel
                  <span class="muted hint">Opens by the tray icon and hides when you click elsewhere. Pin it to keep it open.</span>
                </span>
              </label>
              <label class="radio">
                <input type="radio" name="window-style" value="window" bind:group={settings.windowStyle} onchange={persist} />
                <span>Regular window <span class="muted hint">A window you can move and resize.</span></span>
              </label>
            </fieldset>
            {#if settings.windowStyle === "panel"}
              <fieldset>
                <legend class="label">Panel size</legend>
                {#each panelSizes as size (size.id)}
                  <label class="radio">
                    <input type="radio" name="panel-size" value={size.id} bind:group={settings.panelSize} onchange={persist} />
                    <span>{size.label} <span class="muted hint">{size.hint}</span></span>
                  </label>
                {/each}
              </fieldset>
            {/if}
          {/if}
          {#if !hasPanel || settings.windowStyle === "window"}
            <label class="check">
              <input type="checkbox" bind:checked={settings.closeToTray} onchange={persist} />
              <span>
                Keep sharing when the window is closed
                <span class="muted hint">Ferry stays in the system tray. Use Quit Ferry from the tray to stop.</span>
              </span>
            </label>
          {/if}
        </div>
      </section>
    {/if}

    <section class="glass card">
      <h2>{@render tile("palette")}Appearance</h2>
      <label class="check">
        <input type="checkbox" bind:checked={settings.showArtwork} onchange={persist} />
        <span>
          Show artwork
          <span class="muted hint">The Ferry mascot behind the app. Off by default for a plainer look.</span>
        </span>
      </label>
    </section>

    <section class="glass card">
      <h2>{@render tile("radio-tower")}Connections</h2>
      <p class="muted hint block">
        Ferry connects directly whenever the networks allow it. When they don't, an encrypted relay
        passes the data along.
      </p>
      <fieldset>
        <legend class="sr">Relay servers</legend>
        <label class="radio">
          <input type="radio" name="relay" value="default" bind:group={relayMode} onchange={persist} />
          <span>Public relays <span class="muted hint">Free relays run by the iroh project.</span></span>
        </label>
        <label class="radio">
          <input type="radio" name="relay" value="custom" bind:group={relayMode} />
          <span>My own relay <span class="muted hint">A self-hosted iroh-relay, e.g. on a small VPS.</span></span>
        </label>
        {#if relayMode === "custom"}
          <form
            class="relay-url"
            onsubmit={(e) => {
              e.preventDefault();
              void persist();
            }}
          >
            <input
              type="url"
              class="code"
              aria-label="Your relay's address"
              placeholder="https://relay.example.com"
              autocapitalize="off"
              autocorrect="off"
              spellcheck="false"
              enterkeyhint="done"
              bind:value={relayUrl}
            />
            <div class="relay-buttons">
              <button type="submit" disabled={!relayUrl.trim()}>Save</button>
              <button type="button" class="quiet" onclick={openRelayGuide}>How to</button>
            </div>
          </form>
        {/if}
        <label class="radio">
          <input type="radio" name="relay" value="disabled" bind:group={relayMode} onchange={persist} />
          <span>No relays <span class="muted hint">Only direct connections.</span></span>
        </label>
      </fieldset>
      <label class="check">
        <input
          type="checkbox"
          bind:checked={settings.hideIp}
          disabled={relayMode === "disabled"}
          onchange={persist}
        />
        <span>
          Hide my IP address
          <span class="muted hint">
            Devices on other networks reach you only through the relay, so they never learn your
            IP address or where you are. Devices on your own network still connect directly.
            Transfers over the internet are slower, and the relay operator still sees your
            address; use your own relay or a VPN if that matters. Both people need this on to
            hide their own address. Needs relays.
          </span>
        </span>
      </label>
      <label class="check">
        <input
          type="checkbox"
          bind:checked={settings.shortLinks}
          disabled={relayMode === "disabled"}
          onchange={persist}
        />
        <span>
          Short links
          <span class="muted hint">
            Short links through Ferry's link service. It never stores your files or IP address, but
            could open shares that have no password. Turning this off breaks short links you've sent.
            Needs relays.
          </span>
        </span>
      </label>
      {#if restartNeeded}
        <p class="restart">Restart Ferry to use the new connection settings.</p>
      {/if}
    </section>

  {/if}
  <section class="glass card">
    <h2 id="updates-heading" tabindex="-1">{@render tile("refresh-cw")}Updates</h2>
    {#if updates.info && updates.info.support !== "appStore" && updates.info.support !== "microsoftStore"}
      <label class="check">
        <input
          type="checkbox"
          bind:checked={() => canUpdate && (updates.info?.autoCheck ?? false), setAutoCheck}
          disabled={!canUpdate || updates.saving}
        />
        <span>Check for updates automatically</span>
      </label>
      <div class="update-actions">
        <button
          onclick={() => checkForUpdates()}
          disabled={!canUpdate || updates.checking || updates.installing || !!updates.info.readyVersion}
        >Check now</button>
        {#if updates.info.readyVersion}
          <button onclick={restartToUpdate} disabled={updates.installing || updates.checking || transferring()}>
            {isMobile() ? "Install update" : "Restart to update"}
          </button>
        {/if}
      </div>
    {/if}
    {#if updates.info?.support === "appStore"}
      <p class="muted hint">The App Store keeps Ferry up to date.</p>
    {:else if updates.info?.support === "microsoftStore"}
      <p class="muted hint">The Microsoft Store keeps Ferry up to date.</p>
    {:else if updates.info?.support === "packageManager"}
      <p class="muted hint">Install the latest Ferry package (.deb or .rpm) through your package manager.</p>
    {:else if updates.info?.support === "unavailable"}
      <p class="muted hint">In-app updates are available in supported GitHub release builds.</p>
    {/if}
    <div role="status">
      {#if updates.installing}
        <p class="muted hint">Installing update…</p>
      {:else if updates.checking}
        <p class="muted hint">
          {updates.info?.support === "store" ? "Checking Google Play for updates…" : "Checking for and downloading updates…"}
        </p>
      {:else if updates.info?.readyVersion}
        <p class="muted hint">
          Ferry {updates.info.readyVersion} is ready to install.
          {#if transferring()}Wait for active transfers to finish before {isMobile() ? "updating" : "restarting"}.{/if}
        </p>
      {/if}
      {#if updates.status}<p class="muted hint">{updates.status}</p>{/if}
    </div>
  </section>

  {#if app.developer}
    <section class="glass card developer" aria-labelledby="developer-heading">
      <h2 id="developer-heading">{@render tile("wrench")}Developer</h2>
      <div class="field">
        <span class="label">Device ID</span>
        <div class="value">
          <span class="code path" title={app.status?.nodeId}>{app.status?.nodeId ?? "…"}</span>
          <button onclick={copyId} disabled={!app.status}>Copy</button>
        </div>
      </div>
      {#if app.status?.relayUrl}
        <p class="muted hint relay-line">Home relay: <span class="code">{app.status.relayUrl}</span></p>
      {/if}
      <div class="dev-actions">
        <button onclick={() => resetDialog?.showModal()} disabled={app.deviceIdReset}>New device ID</button>
        <button class="quiet" onclick={() => setDeveloper(false)}>Hide developer options</button>
      </div>
      {#if app.deviceIdReset}
        <p class="restart" role="status">
          {#if app.info?.platform === "ios"}
            Swipe Ferry away in the app switcher, then open it again to use the new device ID.
          {:else}
            Force-stop Ferry in the phone's Settings, under Apps, then open it again to use the new
            device ID.
          {/if}
        </p>
      {/if}
    </section>
  {/if}

  <section class="glass card about" class:artwork={app.showArtwork} aria-labelledby="about-title">
    {#if app.showArtwork}
      <div class="banner" aria-hidden="true"><img src="/art/scene-square.webp" alt="" /></div>
    {:else}
      <img class="icon" src="/ferry-icon.png" alt="" width="56" height="56" />
    {/if}
    <div class="about-text">
      <h2 id="about-title">
        Ferry
        {#if updates.info}
          <!-- Tapped seven times, it turns on the developer options. -->
          <button class="h-count version-tap" onclick={tapVersion} aria-label="Version {updates.info.version}">
            {updates.info.version}
          </button>
        {/if}
      </h2>
      <p class="muted hint">Files go straight from one device to another, end-to-end encrypted.</p>
      <p class="byline">Ferry by Oleksandr Rubtsov</p>
    </div>
    <div class="links">
      <button onclick={() => openLink(api.openProjectPage)} title="github.com/Alexxfromgit/Ferry">Source code</button>
      <button class="quiet" onclick={() => openLink(api.openLicense)}>License</button>
      <button class="quiet" onclick={() => openLink(api.openThirdPartyNotices)}>Third-party notices</button>
    </div>
    <div class="legal">
      <p class="muted">Free software under the GPL-3.0-only with additional terms. It comes with no warranty.</p>
      <p class="muted copyright">Copyright © 2026 Oleksandr Rubtsov</p>
    </div>
  </section>

  <!-- A short guide over the page; clicking outside it or Escape closes it. -->
  <dialog
    bind:this={relayGuide}
    class="guide"
    aria-labelledby="guide-title"
    // The dialog's own padding is the dialog too: close only for clicks outside its box.
    onclick={(e) => backdropClick(e, relayGuide) && relayGuide?.close()}
  >
    <h2 id="guide-title" tabindex="-1" bind:this={guideTitle}>Run your own relay</h2>
    <p class="muted">
      A relay only passes encrypted data along when devices can't connect directly. Your own
      gives steady speed without the public relays' limits.
    </p>
    <h3>On a small server (VPS)</h3>
    <ol>
      <li>Rent a small Linux server; 1 CPU and 512 MB of memory are plenty.</li>
      <li>Point a domain name at it, for example <span class="code">relay.example.com</span>.</li>
      <li>
        Install iroh-relay 1.4, the version Ferry uses:
        <span class="code cmd">cargo install iroh-relay --version "~1.4" --features server</span>
      </li>
      <li>
        Configure it for your domain with a Let's Encrypt certificate (its README has an example),
        and start it.
      </li>
      <li>Open ports 443 and 80 (TCP) and its address-discovery port (UDP).</li>
      <li>Enter <span class="code">https://relay.example.com</span> here, Save, and restart Ferry.</li>
    </ol>
    <h3>Other options</h3>
    <ul>
      <li><strong>A computer at home</strong> with a public IP address: the same steps, with the ports forwarded on your router.</li>
      <li><strong>A hosted relay</strong> from n0, the company behind iroh, if you'd rather not run a server.</li>
    </ul>
    <p class="muted">Works best when both people use it; the sender's relay matters most.</p>
    <div class="reset-actions">
      <button class="quiet" type="button" onclick={() => openLink(api.openRelayGuide)}>Full guide</button>
      <button class="primary" type="button" onclick={() => relayGuide?.close()}>Done</button>
    </div>
  </dialog>

  <dialog bind:this={resetDialog} class="reset-dialog" aria-labelledby="reset-title">
    <h2 id="reset-title">Make a new device ID?</h2>
    <p class="muted">
      Every link, short link, QR code and ticket file you've sent stops working, and downloads from
      you can't resume. Your shares stay, with new links. {app.info?.platform === "ios" ? "Close Ferry and open it again afterwards." : "Ferry restarts."}
    </p>
    <div class="reset-actions">
      <button class="quiet" type="button" onclick={() => resetDialog?.close()}>Cancel</button>
      <button class="primary" type="button" onclick={resetDeviceId} disabled={resetting}>Make new ID</button>
    </div>
  </dialog>
</div>

<style>
  /* ---- iPhone: a large title over inset grouped cards ---- */
  :global(.ios) h1 {
    margin: 4px 0 18px;
    font-size: calc(34px * var(--ios-title));
    letter-spacing: -0.015em;
  }

  :global(.ios) .groups {
    gap: 14px;
  }

  :global(.ios) .card {
    padding: 14px 16px 16px;
    border-radius: var(--ios-r-l);
    font-size: var(--t-sm);
  }

  /* Each card's title leads with its icon tile. */
  :global(.ios) .card h2 {
    display: flex;
    align-items: center;
    gap: 12px;
    margin-bottom: 12px;
    font-size: var(--t-md);
  }

  :global(.ios) .hint {
    font-size: var(--t-xs);
    line-height: 1.35;
  }

  /* On/off rows: the words lead, the switch trails, as in iOS's own Settings. */
  :global(.ios) .check {
    flex-direction: row-reverse;
    justify-content: space-between;
    align-items: center;
    gap: 16px;
    padding: 10px 0;
    border-top: 1px solid var(--ios-sep);
  }

  :global(.ios) .check input,
  :global(.ios) .radio input {
    margin-top: 0;
  }

  :global(.ios) .radio {
    align-items: center;
    gap: 12px;
    padding: 4px 0;
  }

  :global(.ios) fieldset {
    gap: 10px;
    margin-bottom: 6px;
  }

  :global(.ios) .relay-url {
    margin-left: 34px;
  }

  :global(.ios) .path {
    border: none;
    border-radius: var(--ios-r-s);
    background: var(--ios-s2);
  }

  :global(.ios) .restart {
    color: var(--ios-warn);
  }

  /* About: the icon, name and version centred, as an iOS app's About. */
  :global(.ios) .about:not(.artwork) {
    grid-template-columns: minmax(0, 1fr);
    justify-items: center;
    text-align: center;
    padding-top: 22px;
  }

  :global(.ios) .about:not(.artwork) .about-text h2 {
    justify-content: center;
  }

  :global(.ios) .about .icon {
    width: 72px;
    height: 72px;
    margin-bottom: 12px;
    border-radius: 16px;
    box-shadow: 0 0 0 0.5px rgb(255 255 255 / 0.12), 0 10px 30px -10px rgb(255 45 149 / 0.55);
  }

  :global(.ios) .about-text h2 {
    font-size: var(--t-xl);
  }

  /* It sits in a line of text, so its 44-point target reaches past what shows. */
  :global(.ios) .version-tap {
    position: relative;
    min-height: 0;
    font-family: var(--display);
  }

  :global(.ios) .version-tap::after {
    content: "";
    position: absolute;
    inset: min(0px, calc(50% - 22px));
  }

  :global(.ios) .links {
    justify-content: center;
    gap: 4px;
  }

  /* Three links of one kind, in the accent colour, as an iOS about screen's. */
  :global(.ios) .links button {
    border: none;
    background: transparent;
    color: var(--ios-accent);
    font-weight: 600;
    min-height: 44px;
    padding: 0 14px;
  }

  :global(.ios) .legal {
    width: 100%;
    border-top-color: var(--ios-sep);
  }

  :global(.ios) .guide,
  :global(.ios) .reset-dialog {
    font-size: var(--t-sm);
  }

  :global(.ios) .guide h2,
  :global(.ios) .reset-dialog h2 {
    font-size: var(--t-xl);
  }

  :global(.ios) .guide h3 {
    color: var(--ios-accent);
  }

  :global(.ios) .guide .cmd {
    border-radius: var(--ios-r-xs);
    background: var(--ios-s2);
  }

  :global(.ios) .reset-actions {
    gap: 10px;
  }

  :global(.ios) .reset-actions button {
    flex: 1;
  }

  /* ---- Android: M3 settings ---- */
  /* Sections: a small primary-coloured title over a card of rows. */
  :global(.m3) .card {
    padding: 16px;
    border-radius: var(--md-shape-l);
  }

  :global(.m3) .card h2 {
    font-size: 0.875rem;
    font-weight: 600;
    letter-spacing: 0.01em;
    color: var(--md-sys-color-primary);
    margin-bottom: 12px;
  }

  :global(.m3) .about-text h2 {
    font-size: var(--t-lg);
    font-weight: 500;
    color: var(--md-sys-color-on-surface);
  }

  /* On/off rows: the words lead, the switch trails, as in Android's own Settings. */
  :global(.m3) .check {
    flex-direction: row-reverse;
    justify-content: space-between;
    align-items: center;
    gap: 16px;
    padding: 8px 0;
  }

  :global(.m3) .check input {
    margin-top: 0;
  }

  :global(.m3) .radio {
    gap: 16px;
    padding: 4px 0;
  }

  :global(.m3) .radio input {
    margin-top: 0.15rem;
  }

  :global(.m3) .path {
    background: var(--md-sys-color-surface-container-highest);
    border: none;
    border-radius: var(--md-shape-s);
  }

  :global(.m3) .guide,
  :global(.m3) .reset-dialog {
    padding: 24px;
    border: none;
    border-radius: var(--md-shape-xl);
    background: var(--md-sys-color-surface-container-high);
    backdrop-filter: none;
    -webkit-backdrop-filter: none;
    box-shadow: var(--md-elev-3);
  }

  :global(.m3) .guide h2,
  :global(.m3) .reset-dialog h2 {
    font-size: 1.5rem;
    font-weight: 400;
    margin-bottom: 16px;
  }

  :global(.m3) .guide h3 {
    color: var(--md-sys-color-primary);
  }

  :global(.m3) .guide .cmd {
    background: var(--md-sys-color-surface-container-highest);
  }

  :global(.m3) .restart {
    color: var(--md-sys-color-error);
  }

  /* ---- Everywhere ---- */
  h1 {
    margin-bottom: 1.75rem;
  }

  .groups {
    display: grid;
    /* minmax(0, …): long unbroken values (device ID, paths) shrink instead of widening the page. */
    grid-template-columns: minmax(0, 1fr);
    gap: 1rem;
    max-width: 660px;
  }

  .card {
    padding: 1rem 1.2rem 1.1rem;
    border-radius: 14px;
  }

  h2 {
    font-size: var(--t-md);
    margin-bottom: 0.6rem;
  }

  .field {
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    gap: 0.3rem;
  }

  .label {
    font-size: var(--t-sm);
    color: var(--ink-soft);
  }

  .window-groups {
    display: grid;
    gap: 1.1rem;
  }

  legend.label {
    padding: 0;
    margin-bottom: 0.15rem;
  }

  .value {
    display: flex;
    align-items: center;
    gap: 0.75rem;
  }

  .path {
    flex: 1;
    min-width: 0;
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    background: rgb(0 0 0 / 0.35);
    border: 1px solid var(--glass-edge);
    border-radius: 8px;
    padding: 0.45rem 0.7rem;
    font-size: var(--t-sm);
  }

  .hint {
    display: block;
    font-size: var(--t-sm);
  }

  .block {
    margin-bottom: 0.75rem;
  }

  fieldset {
    border: none;
    padding: 0;
    margin: 0;
    display: grid;
    gap: 0.65rem;
  }

  .sr {
    position: absolute;
    width: 1px;
    height: 1px;
    overflow: hidden;
    clip: rect(0 0 0 0);
  }

  .check,
  .radio {
    display: flex;
    gap: 0.6rem;
    align-items: flex-start;
    cursor: pointer;
  }

  .check input,
  .radio input {
    margin-top: 0.3rem;
    accent-color: var(--magenta);
  }

  /* The address gets the full width; its buttons sit underneath. */
  .relay-url {
    display: grid;
    gap: 0.5rem;
    margin-left: 1.6rem;
  }

  .relay-url input {
    width: 100%;
    min-width: 0;
  }

  .relay-buttons {
    display: flex;
    gap: 0.4rem;
  }

  /* Picture and text side by side; the legal lines span the card underneath. */
  .about {
    display: grid;
    grid-template-columns: auto minmax(0, 1fr);
    align-items: center;
    column-gap: 1.1rem;
    overflow: hidden;
  }

  /* The mascot fills the card's left side and fades into it. */
  .about.artwork {
    padding: 0 1.2rem 0 0;
    column-gap: 0.4rem;
  }

  /* A close crop of her: the square scene scaled up, head near the top of the card. */
  .banner {
    position: relative;
    flex: none;
    align-self: stretch;
    width: 190px;
    min-height: 168px;
    overflow: hidden;
    -webkit-mask-image: linear-gradient(to right, #000 60%, transparent);
    mask-image: linear-gradient(to right, #000 60%, transparent);
  }

  .banner img {
    position: absolute;
    width: 380px;
    left: -12px;
    top: -88px;
  }

  .about .icon {
    flex: none;
    border-radius: 14px;
    box-shadow: 0 0 0 1px rgb(255 45 149 / 0.4), 0 0 22px -4px var(--magenta-glow);
  }

  .about-text {
    padding: 0.2rem 0 0.9rem;
  }

  .about.artwork .about-text {
    padding: 1rem 0;
  }

  .about-text h2 {
    display: flex;
    align-items: baseline;
    margin-bottom: 0.35rem;
  }

  /* The version reads as the heading's badge, not a button. */
  .version-tap,
  .version-tap:hover:not(:disabled) {
    padding: 0;
    border: 0;
    background: none;
    backdrop-filter: none;
    box-shadow: none;
    color: var(--ink-soft);
    cursor: default;
  }

  .byline {
    margin-top: 0.45rem;
    font-size: var(--t-sm);
    font-weight: 650;
  }

  /* Under the picture and text, across the card, so the three fit on one row. */
  .links {
    grid-column: 1 / -1;
    display: flex;
    flex-wrap: wrap;
    gap: 0.25rem;
    margin-bottom: 0.9rem;
  }

  .links button {
    padding: 0.35rem 0.55rem;
    font-size: var(--t-sm);
    white-space: nowrap;
  }

  .legal {
    grid-column: 1 / -1;
    display: grid;
    gap: 0.5rem;
    margin-top: 0.15rem;
    padding-top: 0.8rem;
    border-top: 1px solid var(--glass-edge);
    font-size: var(--t-xs);
  }

  .about.artwork .links,
  .about.artwork .legal {
    margin-left: 1.2rem;
  }

  .about.artwork .legal {
    margin-bottom: 1.1rem;
  }

  .copyright {
    text-align: center;
  }

  .relay-line {
    margin-top: 0.5rem;
    overflow-wrap: anywhere;
  }

  .dev-actions {
    display: flex;
    flex-wrap: wrap;
    gap: 0.5rem;
    margin-top: 0.85rem;
  }

  /* Translucent, so the settings stay faintly visible behind it. */
  .guide {
    width: min(30rem, calc(100% - 1.5rem));
    max-height: calc(100% - 2rem);
    overflow-y: auto;
    padding: 1.1rem 1.2rem;
    border: 1px solid rgb(255 45 149 / 0.3);
    border-radius: 14px;
    background: rgb(22 14 24 / 0.78);
    backdrop-filter: blur(14px);
    -webkit-backdrop-filter: blur(14px);
    color: var(--ink);
    font-size: var(--t-sm);
    box-shadow: 0 18px 50px rgb(0 0 0 / 0.5);
  }

  .guide::backdrop {
    background: rgb(0 0 0 / 0.35);
  }

  .guide h2 {
    font-size: var(--t-md);
    outline: none;
  }

  .guide h3 {
    margin: 0.75rem 0 0.3rem;
    font-size: var(--t-sm);
    color: var(--magenta);
  }

  .guide p {
    margin: 0.4rem 0;
  }

  .guide ol,
  .guide ul {
    margin: 0;
    padding-left: 1.2rem;
    display: grid;
    gap: 0.2rem;
  }

  .guide .cmd {
    display: block;
    margin-top: 0.25rem;
    padding: 0.3rem 0.5rem;
    border-radius: 6px;
    background: rgb(0 0 0 / 0.4);
    overflow-wrap: anywhere;
  }

  .guide .reset-actions {
    margin-top: 0.9rem;
  }

  .reset-dialog {
    width: min(27rem, calc(100% - 2rem));
    padding: 1.4rem;
    border: 1px solid var(--glass-edge);
    border-radius: 14px;
    background: var(--night-2);
    color: var(--ink);
  }

  .reset-dialog::backdrop {
    background: rgb(0 0 0 / 0.65);
  }

  .reset-dialog p {
    margin: 0.6rem 0 1.1rem;
  }

  .reset-actions {
    display: flex;
    justify-content: flex-end;
    gap: 0.5rem;
  }

  .restart {
    margin-top: 0.75rem;
    font-weight: 650;
    color: var(--danger);
  }

  .update-actions {
    display: flex;
    flex-wrap: wrap;
    gap: 0.6rem;
    margin: 0.7rem 0;
  }

  /* Phones: smaller links, so all three still fit on one row. */
  @media (max-width: 400px) {
    .links button {
      padding: 0.35rem 0.5rem;
      font-size: var(--t-xs);
    }
  }

  /* Narrow screens: the mascot sits above the text, fading into it downwards. */
  @media (max-width: 600px) {
    .about.artwork {
      grid-template-columns: minmax(0, 1fr);
      align-items: stretch;
      padding: 0 1.2rem 0 1.2rem;
      gap: 0;
    }

    .about.artwork .links,
    .about.artwork .legal {
      margin-left: 0;
    }

    .banner {
      width: auto;
      margin: 0 -1.2rem;
      min-height: 180px;
      -webkit-mask-image: linear-gradient(to bottom, #000 60%, transparent);
      mask-image: linear-gradient(to bottom, #000 60%, transparent);
    }

    .banner img {
      left: 50%;
      width: max(100%, 360px);
      top: -70px;
      transform: translateX(-50%);
    }

    .about.artwork .about-text {
      padding-top: 0;
    }
  }
</style>
