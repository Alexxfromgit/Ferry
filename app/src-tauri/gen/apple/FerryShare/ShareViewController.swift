// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import FerryMobileCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

/// "Ferry" in other apps' share sheets. An extension can't run Ferry's engine (it has little
/// memory and is ended as soon as the sheet closes), so it copies what it is given into the
/// App Group's inbox and leaves a notification; Ferry shares the files when it next opens,
/// as it does with Android's Share menu.
final class ShareViewController: UIViewController {
  private let model = ShareModel()

  override func viewDidLoad() {
    super.viewDidLoad()
    // Ferry is dark, whatever the app sharing to it looks like.
    overrideUserInterfaceStyle = .dark
    let host = UIHostingController(
      rootView: ShareView(model: model) { [weak self, model] in
        // Cancel while copying: nothing is handed to Ferry.
        if case .copying = model.phase {
          model.cancel()
          self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        } else {
          self?.extensionContext?.completeRequest(returningItems: nil)
        }
      })
    addChild(host)
    host.view.frame = view.bounds
    host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(host.view)
    host.didMove(toParent: self)

    let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
    let providers = items.flatMap { $0.attachments ?? [] }
    Task { await model.collect(providers) }
  }
}

@MainActor
@Observable
final class ShareModel {
  enum Phase: Equatable {
    case copying(done: Int, total: Int)
    /// `notified`: the notification that opens Ferry was posted (Ferry may post them).
    case ready(count: Int, notified: Bool)
    case failed(String)
  }

  var phase: Phase = .copying(done: 0, total: 0)
  /// The person cancelled while the files were being copied.
  private var cancelled = false

  func cancel() {
    cancelled = true
  }

  func collect(_ providers: [NSItemProvider]) async {
    guard let inbox = Inbox.shared else {
      phase = .failed("Ferry can't take files right now. Open Ferry and choose them there.")
      return
    }
    let files = providers.filter { Self.fileType(of: $0) != nil }
    guard !files.isEmpty else {
      phase = .failed("Ferry can only share files, photos and videos.")
      return
    }
    do {
      let batch = try inbox.newBatch()
      var names: [String] = []
      for (index, provider) in files.enumerated() {
        guard !cancelled else { break }
        phase = .copying(done: index, total: files.count)
        names.append(try await Self.copy(provider, to: batch, in: inbox).lastPathComponent)
      }
      // A cancelled batch is never marked complete, so Ferry never offers it.
      guard !cancelled else {
        try? FileManager.default.removeItem(at: batch)
        return
      }
      try inbox.complete(batch)
      let notified = await remind(names)
      phase = .ready(count: names.count, notified: notified)
    } catch {
      phase = .failed("Couldn't add the files to Ferry: \(error.localizedDescription)")
    }
  }

  /// The type to read an item as: the file itself, never a preview or a plain text.
  private static func fileType(of provider: NSItemProvider) -> UTType? {
    provider.registeredContentTypes.first { type in
      type.conforms(to: .data) && !type.conforms(to: .plainText) && !type.conforms(to: .url)
    }
  }

  /// Copy one item into the batch. The system's file only lasts as long as its callback.
  private static func copy(_ provider: NSItemProvider, to batch: URL, in inbox: Inbox) async throws -> URL {
    guard let type = fileType(of: provider) else { throw FerryError("Not a file.") }
    let suggested = provider.suggestedName
    return try await withCheckedThrowingContinuation { done in
      _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, error in
        guard let url else {
          done.resume(throwing: error ?? FerryError("Couldn't read a shared item."))
          return
        }
        let ext = url.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "") : url.pathExtension
        let name = suggested.map {
          ext.isEmpty || $0.lowercased().hasSuffix(".\(ext.lowercased())") ? $0 : "\($0).\(ext)"
        } ?? url.lastPathComponent
        let target = inbox.destination(for: name, in: batch)
        do {
          try FileManager.default.copyItem(at: url, to: target)
          done.resume(returning: target)
        } catch {
          done.resume(throwing: error)
        }
      }
    }
  }

  /// A notification that opens Ferry, which turns the files into a share. Ferry asks for
  /// permission when its first transfer starts; until then (or when turned off) none is posted.
  private func remind(_ names: [String]) async -> Bool {
    let center = UNUserNotificationCenter.current()
    let allowed = await withCheckedContinuation { done in
      center.getNotificationSettings { settings in
        done.resume(returning: [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus))
      }
    }
    guard allowed else { return false }
    let content = UNMutableNotificationContent()
    content.title = "Ready to share in Ferry"
    content.body =
      names.count == 1
      ? "“\(names[0])” is ready. Tap to get its link."
      : "\(names.count) items are ready. Tap to get their link."
    let request = UNNotificationRequest(
      identifier: FerryShared.readyNotificationPrefix + UUID().uuidString, content: content,
      trigger: nil)
    return await withCheckedContinuation { done in
      center.add(request) { error in done.resume(returning: error == nil) }
    }
  }
}

struct ShareView: View {
  let model: ShareModel
  let done: () -> Void

  var body: some View {
    VStack(spacing: 18) {
      Image(systemName: symbol)
        .font(.system(size: 44, weight: .semibold))
        .foregroundStyle(Color.ferryMagenta)
        .accessibilityHidden(true)
      Text(title).font(.title3.weight(.semibold)).foregroundStyle(.white)
        .multilineTextAlignment(.center)
      Text(detail).font(.subheadline).foregroundStyle(.white.opacity(0.7))
        .multilineTextAlignment(.center)
      if case .copying(let done, let total) = model.phase, total > 0 {
        ProgressView(value: Double(done), total: Double(total)).tint(.ferryMagenta)
      }
      Button(action: done) {
        Text(isCopying ? "Cancel" : "Done").frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .tint(.ferryMagenta)
      .controlSize(.large)
    }
    .padding(28)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.night)
    .preferredColorScheme(.dark)
  }

  private var isCopying: Bool {
    if case .copying = model.phase { true } else { false }
  }

  private var symbol: String {
    switch model.phase {
    case .copying: "ferry.fill"
    case .ready: "checkmark.circle.fill"
    case .failed: "exclamationmark.triangle.fill"
    }
  }

  private var title: String {
    switch model.phase {
    case .copying: "Adding to Ferry…"
    case .ready(let count, _): count == 1 ? "Ready in Ferry" : "\(count) items ready in Ferry"
    case .failed: "Couldn't add to Ferry"
    }
  }

  private var detail: String {
    switch model.phase {
    case .copying: "Ferry keeps a copy, so you can share it straight from this phone."
    case .ready(_, notified: true): "Open Ferry to get the link. The notification takes you there."
    case .ready: "Open Ferry to get the link."
    case .failed(let message): message
    }
  }
}

extension Color {
  /// Ferry's magenta (`--magenta` in the app's CSS).
  static let ferryMagenta = Color(red: 1, green: 45 / 255, blue: 149 / 255)
  /// Ferry's night background (`--night`).
  static let night = Color(red: 8 / 255, green: 6 / 255, blue: 11 / 255)
}
