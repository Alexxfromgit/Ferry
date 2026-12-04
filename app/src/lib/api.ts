// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import { invoke } from "@tauri-apps/api/core";
import type { Chrome } from "./ios/chrome";
import type { AppInfo, DownloadInfo, NodeStatus, Preview, SaveState, Settings, ShareInfo, UpdateInfo } from "./types";

type IncomingShare = { kind: "link"; link: string } | { kind: "file"; path: string };
/** A preview, or why the sender wants a (different) password first. */
export type PreviewOutcome =
  | { kind: "ready"; preview: Preview }
  | { kind: "passwordRequired" }
  | { kind: "wrongPassword" }
  | { kind: "tooManyGuesses"; retryAfterSecs: number };

export const api = {
  nodeStatus: () => invoke<NodeStatus>("node_status"),
  listShares: () => invoke<ShareInfo[]>("list_shares"),
  /** A share with a link built from the current addresses. */
  getShare: (id: string) => invoke<ShareInfo>("get_share", { id }),
  createShare: (paths: string[]) => invoke<ShareInfo>("create_share", { paths }),
  removeShare: (id: string) => invoke<void>("remove_share", { id }),
  /** Turn a share off (paused) or back on; turning on fails if its files changed. */
  setSharePaused: (id: string, paused: boolean) => invoke<ShareInfo>("set_share_paused", { id, paused }),
  saveShareFile: (id: string, path: string) => invoke<void>("save_share_file", { id, path }),
  /** Protect a share with a password, change it, or remove it (`null`). */
  setSharePassword: (id: string, password: string | null) =>
    invoke<ShareInfo>("set_share_password", { id, password }),
  shareQr: (id: string) => invoke<string>("share_qr", { id }),
  /** The link inside a `.ferry` file. */
  readShareFile: (path: string) => invoke<string>("read_share_file", { path }),
  preview: (link: string, password?: string) =>
    invoke<PreviewOutcome>("preview", { link, password: password ?? null }),
  listDownloads: () => invoke<DownloadInfo[]>("list_downloads"),
  startDownload: (link: string, dest?: string, password?: string) =>
    invoke<DownloadInfo>("start_download", { link, dest: dest ?? null, password: password ?? null }),
  pauseDownload: (id: string) => invoke<void>("pause_download", { id }),
  resumeDownload: (id: string) => invoke<void>("resume_download", { id }),
  removeDownload: (id: string) => invoke<void>("remove_download", { id }),
  revealDownload: (id: string) => invoke<void>("reveal_download", { id }),
  getSettings: () => invoke<Settings>("get_settings"),
  setSettings: (settings: Settings) => invoke<boolean>("set_settings", { settings }),
  /** Whether Ferry has to restart for the saved settings to take effect. */
  restartNeeded: () => invoke<boolean>("restart_needed"),
  updateInfo: () => invoke<UpdateInfo>("update_info"),
  setAutoCheckUpdates: (enabled: boolean) => invoke<void>("set_auto_check_updates", { enabled }),
  checkForUpdates: (automatic: boolean) => invoke<string | null>("check_for_updates", { automatic }),
  installUpdate: () => invoke<void>("install_update"),
  takePendingLinks: () => invoke<IncomingShare[]>("take_pending_links"),
  appInfo: () => invoke<AppInfo>("app_info"),
  // Android only: received files are copied into Downloads/Ferry.
  savedDownloads: () => invoke<Record<string, SaveState>>("saved_downloads"),
  openDownload: (id: string) => invoke<void>("open_download", { id }),
  shareDownload: (id: string) => invoke<void>("share_download", { id }),
  retrySave: (id: string) => invoke<void>("retry_save", { id }),
  // Android only: sending from the phone. Picked files are copied into Ferry and shared.
  pickItems: (kind: "files" | "folder") => invoke<string[]>("pick_items", { kind }),
  takeIncoming: () => invoke<string[][]>("take_incoming"),
  shareItems: (uris: string[]) => invoke<ShareInfo>("share_items", { uris }),
  shareLink: (id: string) => invoke<void>("share_link", { id }),
  // Android only: Back goes to Ferry while something in it is open (see back.svelte.ts).
  setBackEnabled: (enabled: boolean) => setBackEnabled(enabled),
  // iPhone only: the native tab bar over the page (see lib/ios/chrome.ts).
  setChrome: (chrome: Chrome) => invoke<void>("set_chrome", { chrome }),
  // Windows tray panel: pinned, it stays open when focus moves away; held, a dialog is up.
  setPanelPinned: (pinned: boolean) => invoke<void>("set_panel_pinned", { pinned }),
  panelHold: (held: boolean) => invoke<void>("panel_hold", { held }),
  hidePanel: () => invoke<void>("hide_panel"),
  openProjectPage: () => invoke<void>("open_project_page"),
  openLicense: () => invoke<void>("open_license"),
  openRelayGuide: () => invoke<void>("open_relay_guide"),
  openThirdPartyNotices: () => invoke<void>("open_third_party_notices"),
  /** Developer option: a new device key. Returns true when Ferry is restarting to use it. */
  resetDeviceId: () => invoke<boolean>("reset_device_id"),
};

/** How long a request may take before the next one goes anyway, so that one which never
 *  answers can't leave Back stuck as it was. */
export const BACK_TIMEOUT_MS = 2000;

/** What Back should do, and the requests telling the phone so (see `setBackEnabled`). */
let backWanted = false;
let backSending = false;
let backSent: Promise<void> = Promise.resolve();

/** Tell the phone whether Ferry takes Back, one request at a time. Each request runs on its
 *  own thread on the native side, so two at once could land in either order, and a stale
 *  "off" after a dialog opened would send Ferry to the background instead of closing it.
 *  While one is under way, later calls only change what's wanted, which is sent once that one
 *  is done, so the phone always ends up with the latest. Resolves once the phone has been
 *  asked for the latest (it applies requests in the order they arrive); rejects if that last
 *  request failed or didn't answer in time. */
function setBackEnabled(enabled: boolean): Promise<void> {
  backWanted = enabled;
  if (!backSending) {
    backSending = true;
    backSent = sendBack();
  }
  return backSent;
}

async function sendBack(): Promise<void> {
  let sent: boolean | undefined;
  let failed = false;
  let failure: unknown;
  try {
    while (sent !== backWanted) {
      sent = backWanted;
      try {
        await withTimeout(invoke<void>("set_back_enabled", { enabled: sent }), BACK_TIMEOUT_MS);
        failed = false;
      } catch (err) {
        failed = true;
        failure = err;
      }
    }
  } finally {
    // Cleared after the last check, with nothing in between: a later call starts afresh.
    backSending = false;
  }
  if (failed) throw failure;
}

/** `promise`, or a failure once `ms` have passed without it settling. */
function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => {
    timer = setTimeout(() => reject(`No answer in ${ms} ms`), ms);
  });
  return Promise.race([promise, late]).finally(() => clearTimeout(timer));
}

/** Errors from commands arrive as plain strings. */
export function message(err: unknown): string {
  return typeof err === "string" ? err : err instanceof Error ? err.message : String(err);
}
