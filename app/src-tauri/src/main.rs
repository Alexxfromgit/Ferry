// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// Prevents an additional console window on Windows in release builds.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

fn main() {
    ferry_desktop_lib::run()
}
