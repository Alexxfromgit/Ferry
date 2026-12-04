// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! The Microsoft Store build runs from an MSIX package (scripts/msix.ps1). There the Store
//! installs updates, and the package manifest, not the registry, registers `ferry://` links and
//! `.ferry` files: registry writes stay private to the package.

use std::sync::OnceLock;

/// Whether this copy runs from an MSIX package (with package identity).
pub fn packaged() -> bool {
    static PACKAGED: OnceLock<bool> = OnceLock::new();
    *PACKAGED.get_or_init(|| {
        use windows_sys::Win32::{
            Foundation::{APPMODEL_ERROR_NO_PACKAGE, ERROR_INSUFFICIENT_BUFFER},
            Storage::Packaging::Appx::GetCurrentPackageFullName,
        };

        let mut length = 0u32;
        // SAFETY: a zero length with a null buffer only asks for the name's size.
        let result = unsafe { GetCurrentPackageFullName(&mut length, std::ptr::null_mut()) };
        debug_assert!(matches!(
            result,
            ERROR_INSUFFICIENT_BUFFER | APPMODEL_ERROR_NO_PACKAGE
        ));
        result == ERROR_INSUFFICIENT_BUFFER
    })
}

/// Ferry's window needs the WebView2 runtime. Windows 11 includes it, and the installers set it
/// up, but the Store package installs only Ferry, and some Windows 10 PCs don't have the runtime.
/// Without it, this offers the runtime's download and exits instead of failing to open a window.
pub fn require_webview2() {
    if !packaged() || tauri::webview_version().is_ok() {
        return;
    }
    use windows_sys::Win32::UI::WindowsAndMessaging::{
        IDOK, MB_ICONWARNING, MB_OKCANCEL, MessageBoxW,
    };

    let wide = |text: &str| text.encode_utf16().chain([0]).collect::<Vec<u16>>();
    let text = wide(
        "Ferry needs the Microsoft Edge WebView2 Runtime, which isn't installed on this PC.\n\n\
         Choose OK to download it from Microsoft. Install it, then start Ferry again.",
    );
    let caption = wide("Ferry");
    // SAFETY: both strings are NUL-terminated UTF-16 that outlive the call; no owner window.
    let choice = unsafe {
        MessageBoxW(
            std::ptr::null_mut(),
            text.as_ptr(),
            caption.as_ptr(),
            MB_OKCANCEL | MB_ICONWARNING,
        )
    };
    if choice == IDOK {
        // Microsoft's Evergreen bootstrapper, which installs the current runtime.
        let _ = tauri_plugin_opener::open_url(
            "https://go.microsoft.com/fwlink/p/?LinkId=2124703",
            None::<&str>,
        );
    }
    std::process::exit(1);
}
