<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  import { onMount } from "svelte";
  import { writeText } from "@tauri-apps/plugin-clipboard-manager";
  import { open } from "./dialogs";
  import { api, message } from "./api";
  import { app, isMobile, isPanelStyle, toast } from "./store.svelte";
  import {
    canUpdate as updatable,
    checkForUpdates,
    restartToUpdate,
    setAutoCheck,
    transferring,
    updates,
  } from "./updates.svelte";
  import type { Settings } from "./types";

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

  async function copyId() {
    if (app.status) {
      await writeText(app.status.nodeId);
      toast("Device ID copied");
    }
  }
</script>

<h1>Settings</h1>

<div class="groups">
  {#if settings}
    <section class="glass card">
      <h2>Downloads</h2>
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
      <h2>Appearance</h2>
      <label class="check">
        <input type="checkbox" bind:checked={settings.showArtwork} onchange={persist} />
        <span>
          Show artwork
          <span class="muted hint">The Ferry mascot behind the app. Off by default for a plainer look; turn it on to see her behind every screen.</span>
        </span>
      </label>
    </section>

    <section class="glass card">
      <h2>Connections</h2>
      <p class="muted hint block">
        Ferry connects directly whenever the networks allow it. When they don't, an encrypted relay
        passes the data along; relays can't read your files.
      </p>
      <fieldset>
        <legend class="sr">Relay servers</legend>
        <label class="radio">
          <input type="radio" name="relay" value="default" bind:group={relayMode} onchange={persist} />
          <span>Public relays <span class="muted hint">Free relays run by the iroh project. No setup.</span></span>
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
            <input type="url" class="code" placeholder="https://relay.example.com" bind:value={relayUrl} />
            <button type="submit" disabled={!relayUrl.trim()}>Save</button>
          </form>
        {/if}
        <label class="radio">
          <input type="radio" name="relay" value="disabled" bind:group={relayMode} onchange={persist} />
          <span>No relays <span class="muted hint">Only direct connections. Many people abroad won't reach you.</span></span>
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
            Links like ferry.xenvaultinteractive.com/s/K7X2-QP9A-4MZT, through Ferry's link service. For
            each share it stores your device ID, the share's code and token, and your relay: whoever
            runs it could open shares that have no password, like anyone with the link. It never
            stores files, file names or IP addresses. Off: longer links that work without it, and
            your existing short links stop working. Needs relays.
          </span>
        </span>
      </label>
      {#if restartNeeded}
        <p class="restart">Restart Ferry to use the new connection settings.</p>
      {/if}
    </section>

    <section class="glass card">
      <h2>This device</h2>
      <div class="field">
        <span class="label">Device ID</span>
        <div class="value">
          <span class="code path" title={app.status?.nodeId}>{app.status?.nodeId ?? "…"}</span>
          <button onclick={copyId} disabled={!app.status}>Copy</button>
        </div>
      </div>
      <p class="muted hint block">
        Your links contain this ID. It stays the same across restarts, so tickets you already sent
        keep working.
      </p>
      {#if app.status?.relayUrl}
        <p class="muted hint block">Home relay: <span class="code">{app.status.relayUrl}</span></p>
      {/if}
    </section>
  {/if}
  <section class="glass card">
    <h2 id="updates-heading" tabindex="-1">Updates</h2>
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
    {#if updates.info}
      <p class="version muted hint">Current version <span class="code">{updates.info.version}</span></p>
    {/if}
  </section>

  <section class="glass card about" class:artwork={app.showArtwork} aria-labelledby="about-title">
    {#if app.showArtwork}
      <div class="banner" aria-hidden="true"><img src="/art/scene-square.webp" alt="" /></div>
    {:else}
      <img class="icon" src="/ferry-icon.png" alt="" width="56" height="56" />
    {/if}
    <div class="about-text">
      <h2 id="about-title">
        Ferry {#if updates.info}<span class="h-count">{updates.info.version}</span>{/if}
      </h2>
      <p class="muted hint">
        Files go straight from one device to another, end-to-end encrypted.
      </p>
      <p class="muted hint legal">
        Ferry by Oleksandr Rubtsov · github.com/Alexxfromgit/Ferry<br />
        Copyright © 2026 Oleksandr Rubtsov. Free software under the GPL-3.0-only with additional
        terms. It comes with no warranty.
      </p>
      <div class="links">
        <button onclick={() => openLink(api.openProjectPage)}>Source code</button>
        <button class="quiet" onclick={() => openLink(api.openLicense)}>License</button>
        <button class="quiet" onclick={() => openLink(api.openThirdPartyNotices)}>Third-party notices</button>
      </div>
    </div>
  </section>
</div>

<style>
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

  .relay-url {
    display: flex;
    gap: 0.5rem;
    margin-left: 1.6rem;
  }

  .about {
    display: flex;
    align-items: center;
    gap: 1.1rem;
    overflow: hidden;
  }

  /* The mascot fills the card's left side and fades into it. */
  .about.artwork {
    padding: 0 1.2rem 0 0;
    gap: 0.4rem;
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
    padding: 1rem 0;
  }

  .legal {
    margin-top: 0.5rem;
  }

  .links {
    display: flex;
    flex-wrap: wrap;
    gap: 0.5rem;
    margin-top: 0.75rem;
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

  .version {
    margin-top: 0.75rem;
  }

  /* Narrow screens: the mascot sits above the text, fading into it downwards. */
  @media (max-width: 600px) {
    .about.artwork {
      flex-direction: column;
      align-items: stretch;
      padding: 0 1.2rem 0 1.2rem;
      gap: 0;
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
