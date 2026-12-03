// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! What the phone skins ask of the phone itself: touch feedback on both; on Android (Material
//! 3), taking Back while something in Ferry is open to go back from; on iOS, the native Liquid
//! Glass tab bar drawn over the page. The back gesture comes back as `ferry-back` events and
//! tab taps as `ferry-tab` events (see `mobile_send::on_mobile_event`).

use tauri::AppHandle;
#[cfg(target_os = "ios")]
use tauri_plugin_ferry_mobile::Chrome;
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
#[cfg(target_os = "android")]
#[tauri::command]
pub async fn set_back_enabled(app: AppHandle, enabled: bool) -> CmdResult<()> {
    tauri::async_runtime::spawn_blocking(move || app.ferry_mobile().set_back_enabled(enabled))
        .await
        .map_err(fail)?
}

/// Show the native tab bar: which tab is open, its counts, and whether it shows at all.
#[cfg(target_os = "ios")]
#[tauri::command]
pub async fn set_chrome(app: AppHandle, chrome: Chrome) -> CmdResult<()> {
    tauri::async_runtime::spawn_blocking(move || app.ferry_mobile().set_chrome(&chrome))
        .await
        .map_err(fail)?
}
