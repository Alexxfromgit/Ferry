// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// Mirrors the serde types in crates/ferry-core (camelCase JSON).

export type ConnectionKind = "direct" | "relay";

export interface FileEntry {
  name: string;
  size: number;
}

export type SkipReason = "systemFile" | "link" | "emptyFolder" | "unreadable" | "notAFile";

export interface SkippedItem {
  name: string;
  reason: SkipReason;
}

export interface ShareInfo {
  id: string;
  name: string;
  sourcePaths: string[];
  /** Number of files (the list itself stays in the engine). */
  fileCount: number;
  totalSize: number;
  createdAt: number;
  /** The link to send; it names this device and the share, never an IP address. */
  link: string;
  /** The share's short code, e.g. `K7X2QP9A4MZT`. */
  code: string;
  /** Recipients need a password. */
  locked: boolean;
  /** Up to 100 items left out of the share; `skippedCount` is the full number. */
  skipped?: SkippedItem[];
  skippedCount?: number;
  /** Turned off: not served, but kept so it can be turned on again. */
  paused?: boolean;
}

/** How far one receiver of a share has got, as seen by the sender. */
export interface ReceiverProgress {
  /** Stable for the life of the transfer. */
  id: number;
  doneBytes: number;
  /** What this transfer asked for; a resumed download only asks for what it is missing. */
  totalBytes: number;
  bytesPerSec: number;
  etaSecs?: number;
}

/** Upload activity of one share. */
export interface ShareActivity {
  activePeers: number;
  uploadedBytes: number;
  bytesPerSec: number;
  receivers: ReceiverProgress[];
}

export type DownloadStatus =
  | "connecting"
  | "downloading"
  | "exporting"
  | "completed"
  | "paused"
  | "failed";

export interface DownloadInfo {
  id: string;
  /** The sender's link, used to reconnect when resuming. */
  link: string;
  /** The sender's home relay from a short link's lookup, for resuming. */
  relay?: string;
  destDir: string;
  name: string;
  status: DownloadStatus;
  doneBytes: number;
  totalBytes: number;
  createdAt: number;
  savedPath?: string;
  error?: string;
  /** Top-level names chosen in `destDir` when saving started (original → saved as). */
  exportNames?: Record<string, string>;
  bytesPerSec: number;
  etaSecs?: number;
  connection?: ConnectionKind;
}

export interface Preview {
  id: string;
  name: string;
  /** The first 200 files; fileCount is the full number. */
  files: FileEntry[];
  fileCount: number;
  totalSize: number;
  connection?: ConnectionKind;
}

export interface NodeStatus {
  nodeId: string;
  relayUrl?: string;
  directAddresses: string[];
}

export type RelayChoice =
  | { mode: "default" }
  | { mode: "disabled" }
  | { mode: "custom"; url: string };

/** Windows: a panel by the tray icon, or a regular movable window. */
export type WindowStyle = "panel" | "window";
/** The tray panel's size: two fixed sizes, or as tall as the screen allows. */
export type PanelSize = "compact" | "roomy" | "fit";

export interface Settings {
  downloadDir: string;
  relay: RelayChoice;
  closeToTray: boolean;
  showArtwork: boolean;
  windowStyle: WindowStyle;
  panelSize: PanelSize;
  /** Make short links through Ferry's link service. */
  shortLinks: boolean;
  /** Connect to devices elsewhere only through the relay, hiding this device's IP address. */
  hideIp: boolean;
}

export interface AppInfo {
  platform: string;
  mobile: boolean;
  distribution: "desktop" | "play" | "direct" | "appstore";
}

/** On phones: what became of a completed download's files (copied into Downloads/Ferry). */
export type SaveState =
  | { state: "saving" }
  | { state: "saved"; location: string; files: { uri: string; name: string }[] }
  | { state: "failed"; error: string };

export interface UpdateInfo {
  version: string;
  /** `store`: Google Play delivers updates (Android Play build); `appStore`: the App Store does
   *  (iPhone) and `microsoftStore` the Microsoft Store (Windows MSIX build), with nothing for
   *  Ferry to check. */
  support: "available" | "store" | "packageManager" | "unavailable" | "appStore" | "microsoftStore";
  autoCheck: boolean;
  readyVersion: string | null;
}

export type FerryEvent =
  | { type: "importProgress"; opId: number; doneBytes: number; totalBytes: number; currentFile: string }
  | { type: "shareCreated"; share: ShareInfo }
  | { type: "shareRemoved"; shareId: string }
  | { type: "shareUpdated"; share: ShareInfo }
  | ({ type: "shareActivity"; shareId: string } & ShareActivity)
  | { type: "downloadUpdated"; download: DownloadInfo }
  | { type: "downloadRemoved"; downloadId: string };
