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
