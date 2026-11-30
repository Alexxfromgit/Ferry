// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import { api, message } from "./api";
import { activeDownloadCount, app, isMobile } from "./store.svelte";
import type { UpdateInfo } from "./types";

export const updates = $state({
  info: null as UpdateInfo | null,
  checking: false,
  installing: false,
  saving: false,
  status: "",
});

async function refresh() {
  updates.info = await api.updateInfo();
}

export function initUpdates() {
  refresh().catch(() => {
    updates.status = "Ferry couldn't load update settings.";
  });
  const check = () => void checkForUpdates(true);
  const startup = setTimeout(check, 10_000);
  const daily = setInterval(check, 24 * 60 * 60 * 1000);
  return () => {
    clearTimeout(startup);
    clearInterval(daily);
  };
}

/** Whether this copy of Ferry can update itself (or ask Google Play to). */
export function canUpdate(info: UpdateInfo | null = updates.info): boolean {
  return info?.support === "available" || info?.support === "store";
}

export async function setAutoCheck(enabled: boolean) {
  const info = updates.info;
  if (!info || !canUpdate(info) || updates.saving) return;
  updates.saving = true;
  try {
    await api.setAutoCheckUpdates(enabled);
    info.autoCheck = enabled;
    if (enabled) void checkForUpdates(true);
  } catch (err) {
    updates.status = message(err);
  } finally {
    updates.saving = false;
  }
}

export async function checkForUpdates(automatic = false) {
  const info = updates.info;
  if (!info || !canUpdate(info) || updates.checking || updates.installing || info.readyVersion) return;
  if (automatic && !info.autoCheck) return;
  updates.checking = true;
  if (!automatic) updates.status = "";
  try {
    info.readyVersion = await api.checkForUpdates(automatic);
    if (info.readyVersion) updates.status = "";
    else if (!automatic) updates.status = "Ferry is up to date.";
  } catch (err) {
    if (!automatic) updates.status = message(err);
  } finally {
    updates.checking = false;
  }
}

export function transferring() {
  return (
    app.importing !== null ||
    activeDownloadCount() > 0 ||
    // Phones copy finished downloads into Downloads.
    Object.values(app.saved).some((saved) => saved.state === "saving") ||
    Object.values(app.activity).some((share) => share.activePeers > 0)
  );
}

export async function restartToUpdate() {
  if (updates.installing || updates.checking || transferring()) return;
  updates.installing = true;
  updates.status = "";
  try {
    await api.installUpdate();
    // Desktop installers quit Ferry. On phones this only opened Android's installer (or Play's
    // restart), and Ferry is still here if the user backed out: offer the update again.
    if (isMobile()) {
      updates.installing = false;
      await refresh().catch(() => {});
    }
  } catch (err) {
    updates.status = message(err);
    try {
      await refresh();
    } catch {
      // Keep the last known version and show the installation error.
    } finally {
      updates.installing = false;
    }
  }
}
