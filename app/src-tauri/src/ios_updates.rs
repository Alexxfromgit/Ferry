// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! Updates on iPhone come from the App Store, which needs nothing from Ferry: it only tells the
//! Settings screen so (the same `update_info` the desktop and Android builds answer).

use serde::Serialize;
use tauri::AppHandle;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UpdateInfo {
    version: String,
    /// Always `appStore`.
    support: &'static str,
    auto_check: bool,
    ready_version: Option<String>,
}

#[tauri::command]
pub fn update_info(app: AppHandle) -> UpdateInfo {
    UpdateInfo {
        version: app.package_info().version.to_string(),
        support: "appStore",
        auto_check: false,
        ready_version: None,
    }
}
