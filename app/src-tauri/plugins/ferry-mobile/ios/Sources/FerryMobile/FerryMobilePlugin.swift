// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import FerryMobileCore
  import Tauri
  import UIKit
  import WebKit

  /// Called from Ferry's Rust code only (see `plugins/ferry-mobile/src/lib.rs`), with the same
  /// commands as the Android plugin. Tauri hands commands over on its IPC queue; each one hops to
  /// the main actor, where [Phone] does the work, and resolves when it is done.
  final class FerryMobilePlugin: Plugin {
    private let phone = Phone()

    override func load(webview: WKWebView) {
      super.load(webview: webview)
      // Still during launch, before iOS delivers a file that opened Ferry, and after the app
      // delegate exists (it doesn't yet when the plugin is made). On the main thread.
      MainActor.assumeIsolated { OpenedFiles.install() }
      // The page draws edge to edge and keeps clear of the status bar and the home indicator
      // itself (viewport-fit=cover and env(safe-area-inset-*)). Left to adjust, the scroll view
      // insets the page as well, which leaves an empty band under the tab bar.
      webview.scrollView.contentInsetAdjustmentBehavior = .never
      // Only the page's own content area scrolls; the page as a whole doesn't bounce.
      webview.scrollView.bounces = false
      let manager = Unchecked(manager)
      let page = Unchecked(webview)
      Task { @MainActor [phone] in
        phone.start { manager.value.viewController }
        // The page fits itself above the keyboard rather than being scrolled under the status
        // bar.
        phone.fitKeyboard(page.value)
      }
    }

    /// Rust's event channel. Files shared to Ferry before it was set are delivered now.
    @objc func watch(_ invoke: Invoke) throws {
      let channel = Unchecked(try invoke.parseArgs(WatchArgs.self).channel)
      respond(invoke) { phone in
        phone.watch(channel)
        return Empty()
      }
    }

    @objc func pickFiles(_ invoke: Invoke) {
      respond(invoke) { phone in Picked(uris: try await phone.pickFiles()) }
    }

    @objc func pickFolder(_ invoke: Invoke) {
      respond(invoke) { phone in Picked(uris: try await phone.pickFolder()) }
    }

    @objc func stage(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(StageArgs.self)
      respond(invoke) { phone in try await phone.stage(args.uris, into: args.dest) }
    }

    @objc func readOpenedFile(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(UriArgs.self)
      respond(invoke) { phone in OpenedFile(bytes: try await phone.readOpened(args.uri)) }
    }

    @objc func shareText(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(TextArgs.self)
      respond(invoke) { phone in
        try await phone.shareText(args.text, title: args.title)
        return Empty()
      }
    }

    @objc func saveToDownloads(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(SaveArgs.self)
      respond(invoke) { phone in try await phone.save(args.path, relativeDir: args.relativeDir) }
    }

    @objc func open(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(UriArgs.self)
      respond(invoke) { phone in
        try await phone.open(args.uri)
        return Empty()
      }
    }

    @objc func share(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(UrisArgs.self)
      respond(invoke) { phone in
        try await phone.share(args.uris)
        return Empty()
      }
    }

    @objc func showDownloads(_ invoke: Invoke) {
      respond(invoke) { phone in
        try await phone.showDownloads()
        return Empty()
      }
    }

    @objc func setTransfer(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(TransferArgs.self)
      respond(invoke) { phone in
        phone.setTransfer(args.active ? args.status : nil)
        return Empty()
      }
    }

    /// The native tab bar (see `Chrome.swift`).
    @objc func setChrome(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(ChromeArgs.self)
      respond(invoke) { phone in
        phone.setChrome(args)
        return Empty()
      }
    }

    @objc func haptic(_ invoke: Invoke) throws {
      let args = try invoke.parseArgs(HapticArgs.self)
      respond(invoke) { phone in
        phone.haptic(args.kind)
        return Empty()
      }
    }

    /// Run `body` on the main actor and answer `invoke` with its result or its error.
    private func respond<T: Encodable & Sendable>(
      _ invoke: Invoke, _ body: @escaping @MainActor @Sendable (Phone) async throws -> T
    ) {
      let call = Unchecked(invoke)
      Task { @MainActor [phone] in
        do {
          call.value.resolve(try await body(phone))
        } catch {
          call.value.reject(error.localizedDescription)
        }
      }
    }
  }

  /// Something Tauri's (pre-concurrency) API hands out that may safely cross into another
  /// isolation domain: answering an `Invoke` or sending on a `Channel` only calls into Rust,
  /// which is thread-safe.
  struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
  }

  struct Empty: Encodable, Sendable {}

  struct Picked: Encodable, Sendable {
    let uris: [String]
  }

  struct OpenedFile: Encodable, Sendable {
    let bytes: [UInt8]
  }

  struct WatchArgs: Decodable {
    let channel: Channel
  }

  struct StageArgs: Decodable, Sendable {
    let uris: [String]
    let dest: String
  }

  struct TextArgs: Decodable, Sendable {
    let text: String
    let title: String?
  }

  struct SaveArgs: Decodable, Sendable {
    let path: String
    let relativeDir: String
  }

  struct UriArgs: Decodable, Sendable {
    let uri: String
  }

  struct UrisArgs: Decodable, Sendable {
    let uris: [String]
  }

  struct HapticArgs: Decodable, Sendable {
    /// Rust's `Haptic`: "tick", "confirm" or "reject".
    let kind: String
  }

  /// What Rust's `TransferStatus` says, flattened next to `active`.
  struct TransferArgs: Decodable, Sendable {
    let active: Bool
    let title: String?
    let text: String?
    let progress: Int?
    let sharing: Bool?
    let downloading: Bool?

    var status: TransferStatus {
      TransferStatus(
        title: title ?? "Ferry", text: text ?? "", progress: progress, sharing: sharing ?? false,
        downloading: downloading ?? false)
    }
  }

  @_cdecl("init_plugin_ferry_mobile")
  func initPlugin() -> Plugin {
    FerryMobilePlugin()
  }
#endif
