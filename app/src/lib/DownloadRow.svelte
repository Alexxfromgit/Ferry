<!-- SPDX-License-Identifier: GPL-3.0-only -->
<!-- Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md. -->
<script lang="ts">
  import { ask } from "./dialogs";
  import { api, message } from "./api";
  import { bytes, duration, shortId } from "./format";
  import { app, downloadsName, isAndroid, isMobile, savedLocation, toast } from "./store.svelte";
  import type { DownloadInfo } from "./types";

  import { slide } from "svelte/transition";
  import Icon from "./m3/Icon.svelte";

  /** `motion`: how long the row takes to slide in and out (0: it doesn't). */
  let { download, motion = 0 }: { download: DownloadInfo; motion?: number } = $props();

  const percent = $derived(
    download.totalBytes > 0 ? Math.min(100, (download.doneBytes / download.totalBytes) * 100) : 0,
  );

  const title = $derived(download.name || `Share ${shortId(download.id)}`);

  /** Phones: where the files went once copied out of Ferry into Downloads. */
  const saved = $derived(app.saved[download.id]);
  const savedFiles = $derived(saved?.state === "saved" ? saved.files.length : 0);

  const detail = $derived.by(() => {
    const d = download;
    switch (d.status) {
      case "connecting":
        return "Contacting the sender…";
      case "downloading":
        return `${bytes(d.doneBytes)} of ${bytes(d.totalBytes)}`;
      case "exporting":
        return "Saving files…";
      case "completed":
        if (isMobile()) {
          if (saved?.state === "saved") return `${bytes(d.totalBytes)} · ${savedLocation(saved.location)}`;
          if (saved?.state === "failed") return `Couldn't save to ${downloadsName()}: ${saved.error}`;
          return `Saving to ${downloadsName()}…`;
        }
        return `${bytes(d.totalBytes)}, saved`;
      case "paused":
        return d.totalBytes > 0 ? `Paused at ${bytes(d.doneBytes)} of ${bytes(d.totalBytes)}` : "Paused";
      case "failed":
        return d.error ?? "Stopped with an error";
    }
  });

  const showBar = $derived(["downloading", "paused", "exporting"].includes(download.status));

  /** Speed and time left, shown in their own column while downloading. */
  const rate = $derived.by(() => {
    const d = download;
    if (d.status !== "downloading") return null;
    const speed = d.bytesPerSec > 0 ? `↓ ${bytes(d.bytesPerSec)}/s` : "↓ stalled";
    return d.etaSecs != null ? `${speed} · ${duration(d.etaSecs)}` : speed;
  });

  async function act(fn: () => Promise<void>, failure: string) {
    try {
      await fn();
    } catch (err) {
      toast(`${failure}: ${message(err)}`, true);
    }
  }

  async function remove() {
    const finished = download.status === "completed";
    if (!finished) {
      const ok = await ask("The part downloaded so far will be discarded.", {
        title: `Remove ${title}?`,
        kind: "warning",
        okLabel: "Remove",
        cancelLabel: "Keep",
      });
      if (!ok) return;
    }
    await act(() => api.removeDownload(download.id), "Couldn't remove the download");
  }
</script>

<li class="row" data-status={download.status} transition:slide={{ duration: motion }}>
  {#if isAndroid()}
    <span class="lead" aria-hidden="true">
      <Icon name={download.status === "completed" ? "download_done" : download.status === "failed" ? "error" : "description"} />
    </span>
  {/if}
  <div class="main">
    <div class="top">
      <strong class="name" {title}>{title}</strong>
      {#if download.connection && download.status === "downloading"}
        <span
          class="via" data-kind={download.connection}
          title={download.connection === "direct"
            ? "Data flows straight between you and the sender."
            : "No direct path through the networks in between, so data passes an encrypted relay. Slower, but private."}
        >
          {download.connection === "direct" ? "Direct" : "Via relay"}
        </span>
      {/if}
    </div>
    {#if showBar}
      <div class="progress">
        <div
          class="bar"
          role="progressbar"
          aria-label="{title} progress"
          aria-valuemin="0"
          aria-valuemax="100"
          aria-valuenow={Math.round(percent)}
        >
          <span style:width="{percent}%"></span>
        </div>
        <span class="pct">{Math.floor(percent)}%</span>
      </div>
    {/if}
    <div class="info">
      <p class="detail" class:error={download.status === "failed" || saved?.state === "failed"}>{detail}</p>
      {#if rate}<p class="rate">{rate}</p>{/if}
    </div>
  </div>

  <div class="actions">
    {#if download.status === "downloading" || download.status === "connecting"}
      <button onclick={() => act(() => api.pauseDownload(download.id), "Couldn't pause")}>Pause</button>
    {:else if download.status === "paused" || download.status === "failed"}
      <button onclick={() => act(() => api.resumeDownload(download.id), "Couldn't resume")}>
        {download.status === "failed" ? "Try again" : "Resume"}
      </button>
    {:else if download.status === "completed" && isMobile()}
      {#if saved?.state === "saved"}
        <button onclick={() => act(() => api.openDownload(download.id), "Couldn't open it")}>
          {savedFiles === 1 ? "Open" : "Show"}
        </button>
        <button onclick={() => act(() => api.shareDownload(download.id), "Couldn't share it")}>Share</button>
      {:else if saved?.state === "failed"}
        <button onclick={() => act(() => api.retrySave(download.id), "Couldn't save it")}>Try again</button>
      {/if}
    {:else if download.status === "completed" && download.savedPath}
      <button onclick={() => act(() => api.revealDownload(download.id), "Couldn't open the folder")}>
        Show in folder
      </button>
    {/if}
    {#if isAndroid()}
      <button
        class="icon"
        onclick={remove}
        disabled={download.status === "exporting"}
        aria-label={download.status === "completed" ? `Clear ${title}` : `Remove ${title}`}
        title={download.status === "completed" ? "Clear" : "Remove"}
      >
        <Icon name={download.status === "completed" ? "close" : "delete"} />
      </button>
    {:else}
    <button class="quiet danger" onclick={remove} disabled={download.status === "exporting"}>
      {download.status === "completed" ? "Clear" : "Remove"}
    </button>
    {/if}
  </div>
</li>

<style>
  /* ---- Android: an M3 list item, a leading icon in a tonal circle ---- */
  .lead {
    flex: none;
    display: grid;
    place-items: center;
    width: 40px;
    height: 40px;
    border-radius: 50%;
    background: var(--md-sys-color-secondary-container);
    color: var(--md-sys-color-on-secondary-container);
  }

  [data-status="completed"] .lead {
    background: var(--md-sys-color-primary-container);
    color: var(--md-sys-color-on-primary-container);
  }

  [data-status="failed"] .lead {
    background: var(--md-sys-color-error-container);
    color: var(--md-sys-color-on-error-container);
  }

  :global(.m3) .row {
    gap: 16px;
    padding: 12px 0;
    border-bottom-color: var(--md-sys-color-outline-variant);
  }

  :global(.m3) .via[data-kind="relay"] {
    background: color-mix(in srgb, var(--md-sys-color-tertiary) 16%, transparent);
  }

  /* ---- Everywhere ---- */
  .row {
    display: flex;
    gap: 1.25rem;
    align-items: center;
    padding: 0.9rem 0;
    border-bottom: 1px solid var(--glass-edge);
  }

  .row:last-child {
    border-bottom: none;
  }

  .main {
    flex: 1;
    min-width: 0;
    display: grid;
    grid-template-columns: minmax(0, 1fr);
    gap: 0.35rem;
  }

  .top {
    display: flex;
    align-items: baseline;
    gap: 0.75rem;
  }

  .name {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .via {
    flex: none;
    font-size: var(--t-xs);
    font-weight: 650;
    padding: 0 0.5rem;
    border-radius: 999px;
    color: var(--magenta);
    background: var(--magenta-soft);
  }

  .via[data-kind="relay"] {
    color: var(--relay);
    background: rgb(183 156 255 / 0.14);
  }

  .progress {
    display: grid;
    grid-template-columns: 1fr 2.8rem;
    align-items: center;
    gap: 0.6rem;
  }

  .pct {
    text-align: right;
    font-size: var(--t-xs);
    font-weight: 650;
    font-variation-settings: var(--mono);
    font-variant-numeric: tabular-nums;
  }

  .info {
    display: flex;
    justify-content: space-between;
    gap: 1rem;
    min-width: 0;
  }

  .detail {
    min-width: 0;
    font-size: var(--t-sm);
    color: var(--ink-soft);
    font-variant-numeric: tabular-nums;
  }

  .rate {
    flex: none;
    font-size: var(--t-sm);
    color: var(--ink);
    font-variant-numeric: tabular-nums;
  }

  .detail.error {
    color: var(--danger);
  }

  .actions {
    display: flex;
    gap: 0.4rem;
    flex: none;
  }

  /* Narrow screens: actions get their own line under the progress. */
  @media (max-width: 600px) {
    .row {
      flex-direction: column;
      align-items: stretch;
      gap: 0.6rem;
    }

    :global(.m3) .row {
      display: grid;
      grid-template-columns: auto minmax(0, 1fr);
      column-gap: 16px;
      row-gap: 8px;
    }

    :global(.m3) .row .actions {
      grid-column: 2;
    }

    .info {
      flex-direction: column;
      gap: 0.15rem;
    }

    .actions {
      justify-content: flex-end;
    }
  }

  /* iPhone: rows of a grouped list, with small capsule actions. */
  :global(.ios) .row {
    gap: 10px;
    padding: 14px 0;
    border-bottom-color: var(--ios-sep);
  }

  :global(.ios) .name {
    font-size: var(--t-md);
    font-weight: 600;
  }

  :global(.ios) .pct {
    font-family: var(--display);
    font-size: var(--t-xs);
    font-weight: 750;
  }

  :global(.ios) .detail,
  :global(.ios) .rate {
    font-size: var(--t-xs);
  }

  :global(.ios) .rate {
    color: var(--ios-fg2);
  }

  :global(.ios) .actions {
    gap: 8px;
  }

  :global(.ios) .actions button {
    min-height: 44px;
    padding: 0 16px;
    font-size: var(--t-sm);
  }

  :global(.ios) .actions button.quiet {
    padding: 0 6px;
  }

  /* Android: the same, by the list's own width, so a row in a pane (two panes on wide
     screens) stacks too. */
  @container (max-width: 560px) {
    :global(.m3) .row {
      display: grid;
      grid-template-columns: auto minmax(0, 1fr);
      align-items: stretch;
      column-gap: 16px;
      row-gap: 8px;
    }

    :global(.m3) .row .actions {
      grid-column: 2;
      justify-content: flex-end;
    }

    :global(.m3) .info {
      flex-direction: column;
      gap: 0.15rem;
    }
  }

  [data-status="paused"] .bar > :global(span) {
    background: var(--ink-soft);
  }
</style>
