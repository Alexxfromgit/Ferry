// swift-tools-version:6.0
// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
// The iOS half of Ferry's phone integration (the Android half is in ../android). Built by the
// plugin's build script through Tauri; `swift test` runs FerryMobileCore's tests on a Mac.

import PackageDescription

let package = Package(
  name: "tauri-plugin-ferry-mobile",
  platforms: [
    .iOS("26.0"),
    // Only so FerryMobileCore's tests run on a Mac; the plugin itself is iOS only.
    .macOS("15.0"),
  ],
  products: [
    // Also linked by the app's Live Activity widget, which shares its activity type.
    .library(name: "FerryMobileCore", targets: ["FerryMobileCore"]),
    .library(
      name: "tauri-plugin-ferry-mobile",
      type: .static,
      targets: ["tauri-plugin-ferry-mobile"])
  ],
  dependencies: [
    .package(name: "Tauri", path: "../.tauri/tauri-api")
  ],
  targets: [
    // File handling with no UI and no Tauri, so it is tested on its own.
    .target(
      name: "FerryMobileCore",
      path: "Sources/FerryMobileCore"),
    .target(
      name: "tauri-plugin-ferry-mobile",
      dependencies: [
        "FerryMobileCore",
        .byName(name: "Tauri"),
      ],
      path: "Sources/FerryMobile"),
    .testTarget(
      name: "FerryMobileCoreTests",
      dependencies: ["FerryMobileCore"],
      path: "Tests/FerryMobileCoreTests"),
  ]
)
