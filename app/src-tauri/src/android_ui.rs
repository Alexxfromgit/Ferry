// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! What the Android skin (Material 3) asks of the phone itself: touch feedback, and taking
//! Back while something in Ferry is open to go back from. The gesture itself comes back as
//! `ferry-back` events (see `mobile_send::on_mobile_event`).

use tauri::AppHandle;
use tauri_plugin_ferry_mobile::{FerryMobileExt, Haptic};

use crate::{CmdResult, fail};

/// Play the touch feedback for `kind`.
#[tauri::command]
pub async fn haptic(app: AppHandle, kind: Haptic) -> CmdResult<()> {
    tauri::async_runtime::spawn_blocking(move || app.ferry_mobile().haptic(kind))
        .await
        .map_err(fail)?
}

/// Let Ferry take Back (`true`), or leave it to the system.
#[tauri::command]
pub async fn set_back_enabled(app: AppHandle, enabled: bool) -> CmdResult<()> {
    tauri::async_runtime::spawn_blocking(move || app.ferry_mobile().set_back_enabled(enabled))
        .await
        .map_err(fail)?
}
