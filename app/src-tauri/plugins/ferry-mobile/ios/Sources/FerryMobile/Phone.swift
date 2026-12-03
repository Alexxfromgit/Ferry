// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import FerryMobileCore
  import QuickLook
  import Tauri
  import UIKit
  import UserNotifications
  import WebKit

  /// What the transfer status (on Android, the notification) shows.
  struct TransferStatus: Equatable, Sendable {
    let title: String
    let text: String
    /// Percent, or `nil` when there is no progress to show.
    let progress: Int?
    /// Shares are on: Ferry has to stay reachable.
    let sharing: Bool
    /// Something is downloading, which iOS may let carry on in the background.
    let downloading: Bool
  }

  /// Events for Rust's `MobileEvent`.
  private struct Event: Encodable, Sendable {
    let type: String
  }

  private struct TabEvent: Encodable, Sendable {
    let type = "tab"
    let view: String
  }

  private struct SharedEvent: Encodable, Sendable {
    let type = "shared"
    let uris: [String]
  }

  private struct StageProgressEvent: Encodable, Sendable {
    let type = "stageProgress"
    let doneBytes: Int64
    let totalBytes: Int64
  }

  /// The iOS side of Ferry's phone integration. Everything here runs on the main actor; file
  /// copies run detached from it.
  @MainActor
  final class Phone {
    private var events: Unchecked<Channel>?
    private let pickers = Pickers()
    private var background: Background?
    private var live: LiveTransfer?
    private var continued: ContinuedDownload?
    private var preview: PreviewSource?
    private var askedForNotifications = false
    private lazy var chrome = ChromeHost()
    private var keyboard: KeyboardFit?
    private weak var webview: WKWebView?
    /// Tauri's root view controller.
    private var root: () -> UIViewController? = { nil }

    nonisolated init() {}

    /// Ferry's storage for files it receives, shown in Files under On My iPhone › Ferry.
    private var documents: URL {
      URL.documentsDirectory
    }

    func start(root: @escaping () -> UIViewController?) {
      self.root = root
      chrome.model.onSelect = { [weak self] view in self?.emit(TabEvent(view: view)) }
      background = Background { [weak self] phase in self?.backgroundChanged(phase) }
      live = LiveTransfer()
      live?.retryWhenActive()
      continued = ContinuedDownload { [weak self] in self?.continuedEnded() }
      live?.endLeftovers()
      NotificationCenter.default.addObserver(
        forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.takeSharedFiles()
          Self.removeOpenFerryPrompts()
        }
      }
      pickers.removeLeftovers()
      Inbox.shared?.recover()
      excludeFromBackup()
    }

    func watch(_ channel: Unchecked<Channel>) {
      events = channel
      takeSharedFiles()
      Self.removeOpenFerryPrompts()
    }

    /// Ferry is open: notifications that only asked for that ("Sharing paused", files ready
    /// from the share sheet) would linger in Notification Center saying nothing.
    private nonisolated static func removeOpenFerryPrompts() {
      UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
        let prompts = delivered.map(\.request.identifier).filter(FerryShared.asksToOpenFerry)
        guard !prompts.isEmpty else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: prompts)
      }
    }

    /// Files shared to Ferry from other apps' share sheets since Ferry last looked; Ferry shares
    /// each batch as one share, as it does on Android.
    private func takeSharedFiles() {
      guard events != nil, let inbox = Inbox.shared else { return }
      for batch in inbox.takeBatches() {
        emit(SharedEvent(uris: pickers.remember(batch)))
      }
    }

    private func emit<T: Encodable & Sendable>(_ event: T) {
      do {
        try events?.value.send(event)
      } catch {
        Logger.error("could not send an event to Ferry: \(error)")
      }
    }

    // ---------------------------------------------------------------- sending

    func pickFiles() async throws -> [String] {
      try await pickers.pickFiles(from: try presenter())
    }

    func pickFolder() async throws -> [String] {
      try await pickers.pickFolder(from: try presenter())
    }

    /// Copy picked items into `dest` (an empty folder in Ferry's storage), off the main actor.
    func stage(_ uris: [String], into dest: String) async throws -> Staged {
      let sources = try pickers.take(uris)
      let events = self.events
      let destination = URL(filePath: dest, directoryHint: .isDirectory)
      defer { pickers.discard(sources) }
      return try await Task.detached(priority: .userInitiated) {
        let scoped = sources.map { $0.startAccessingSecurityScopedResource() }
        defer {
          for (url, accessing) in zip(sources, scoped) where accessing {
            url.stopAccessingSecurityScopedResource()
          }
        }
        return try Staging().copy(sources, into: destination) { done, total in
          try? events?.value.send(StageProgressEvent(doneBytes: done, totalBytes: total))
        }
      }.value
    }

    func shareText(_ text: String, title: String?) async throws {
      try await presentShareSheet(items: [text], subject: title)
    }

    // -------------------------------------------------------------- receiving

    func save(_ path: String, relativeDir: String) async throws -> SavedFile {
      let file = URL(filePath: path)
      let documents = self.documents
      return try await Task.detached(priority: .userInitiated) {
        try Saving.save(file: file, relativeDir: relativeDir, documents: documents)
      }.value
    }

    /// Preview a saved file with Quick Look, which also offers Share and Open In.
    func open(_ uri: String) async throws {
      let url = try savedFile(uri)
      let source = PreviewSource(url)
      preview = source
      let controller = QLPreviewController()
      controller.dataSource = source
      try await present(controller)
    }

    func share(_ uris: [String]) async throws {
      guard !uris.isEmpty else { throw FerryError("Nothing to share") }
      try await presentShareSheet(items: try uris.map(savedFile), subject: nil)
    }

    /// Open Ferry's folder in the Files app.
    func showDownloads() async throws {
      let folder = documents.appending(path: "Ferry", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      var parts = URLComponents()
      parts.scheme = "shareddocuments"
      parts.path = folder.path(percentEncoded: false)
      guard let url = parts.url, await UIApplication.shared.open(url) else {
        throw FerryError("Couldn't open the Files app.")
      }
    }

    /// Only files Ferry saved itself may be opened or shared.
    private func savedFile(_ uri: String) throws -> URL {
      guard let url = URL(string: uri), url.isFileURL, url.isInside(documents) else {
        throw FerryError("Ferry can't open this file.")
      }
      guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else {
        throw FerryError("The file is no longer there. It may have been moved or deleted in Files.")
      }
      return url
    }

    /// A ticket file opened in Ferry from Files or another app. When it lives outside Ferry's
    /// container, iOS lends it only through the URL it handed over, so it's read here.
    func readOpened(_ uri: String) async throws -> [UInt8] {
      guard let url = URL(string: uri), url.isFileURL, url.pathExtension.lowercased() == "ferry"
      else {
        throw FerryError("That is not a Ferry ticket file (.ferry).")
      }
      // The URL iOS handed over when the file was opened carries the permission to read it;
      // one rebuilt from the string doesn't, for a file outside Ferry's container.
      let opened = OpenedFiles.take(url)
      let source = opened?.url ?? url
      let started = opened?.accessing ?? false
      return try await Task.detached(priority: .userInitiated) {
        let accessing = started || source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        // Coordinated, so a file in iCloud Drive is downloaded first.
        var failure: NSError?
        var read: Result<Data, any Error> = .failure(FerryError("Couldn't read the file."))
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &failure) { url in
          read = Result {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            // Ticket files are small; Rust checks the format and the size.
            return try handle.read(upToCount: Self.openedFileLimit) ?? Data()
          }
        }
        if let failure { throw failure }
        return [UInt8](try read.get())
      }.value
    }

    private nonisolated static let openedFileLimit = 1 << 20

    // ------------------------------------------------------------- transfers

    /// Keep Ferry running for the time iOS allows after it leaves the screen, while something
    /// is transferring or a share is on. `nil` when nothing is.
    func setTransfer(_ status: TransferStatus?) {
      if status != nil { askForNotifications() }
      background?.update(status)
      continued?.update(status, downloading: status?.downloading ?? false)
      showActivity()
    }

    /// Returns the notification and the Live Activity update it started, which have to go out
    /// before iOS suspends Ferry.
    private func backgroundChanged(_ phase: BackgroundPhase) -> Task<Void, Never> {
      // While iOS carries a download on, Ferry isn't paused when the usual time runs out.
      let notified = phase == .paused && continued?.isRunning != true ? backgroundEnded() : nil
      let shown = showActivity()
      return Task {
        await notified?.value
        await shown?.value
      }
    }

    /// iOS stopped carrying the download on: it finished, the person cancelled it, or iOS
    /// ended it. If the usual background time is over by now, Ferry is about to be suspended.
    private func continuedEnded() -> Task<Void, Never> {
      let notified = background?.phase == .paused ? backgroundEnded() : nil
      let shown = showActivity()
      return Task {
        await notified?.value
        await shown?.value
      }
    }

    /// The Live Activity for what Ferry is doing now, counting down while iOS lets it run in
    /// the background. Returns the update.
    @discardableResult
    private func showActivity() -> Task<Void, Never>? {
      guard let background else { return nil }
      // No countdown while iOS carries a download on: Ferry keeps running until it's done.
      let phase = continued?.isRunning == true ? .active : background.phase
      switch (background.status, phase) {
      case (let status?, .paused) where status.sharing:
        return live?.show(
          .init(
            title: "Sharing paused", text: "Open Ferry so others can keep downloading.",
            progress: nil, sharing: true, paused: true))
      case (let status?, .running(let until)):
        return live?.show(
          .init(
            title: status.title, text: status.text, progress: status.progress,
            sharing: status.sharing, pausesAt: until))
      case (let status?, _):
        return live?.show(
          .init(
            title: status.title, text: status.text, progress: status.progress,
            sharing: status.sharing))
      case (nil, _):
        return live?.show(nil)
      }
    }

    /// iOS is about to suspend Ferry: shares can't be reached until it is opened again. A
    /// download only waits, and carries on when Ferry is opened, so it needs no word. Returns
    /// the notification being posted.
    private func backgroundEnded() -> Task<Void, Never>? {
      guard background?.status?.sharing == true else { return nil }
      emit(Event(type: "backgroundEnded"))
      let content = UNMutableNotificationContent()
      content.title = "Sharing paused"
      content.body = "iOS paused Ferry in the background. Open Ferry so others can keep downloading."
      let request = UNNotificationRequest(
        identifier: FerryShared.pausedNotificationID, content: content, trigger: nil)
      return Task {
        await withCheckedContinuation { done in
          UNUserNotificationCenter.current().add(request) { _ in done.resume() }
        }
      }
    }

    private func askForNotifications() {
      guard !askedForNotifications else { return }
      askedForNotifications = true
      UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    // ------------------------------------------------------------------ chrome

    /// Show the tab bar as the page says. It goes over Tauri's view the first time: by then
    /// the page is up, so that view is there.
    func setChrome(_ args: ChromeArgs) {
      if !chrome.installed, let root = root() {
        repairSafeArea(of: root)
        chrome.install(in: root, page: webview?.scrollView)
      }
      chrome.apply(args)
    }

    /// Tauri's window is made before it joins its scene, and a window that gets its scene
    /// after its root view controller keeps the safe area it started with: turned sideways,
    /// the page would still keep clear of a notch at the top (none there in landscape) and not
    /// of the Dynamic Island at the side. Setting the root view controller again, now that the
    /// window is in its scene, has UIKit follow the scene's orientation from then on (checked
    /// on the simulator and an iPhone Air, iOS 26.7).
    ///
    /// The app is portrait only for now (project.yml), so this does nothing until a landscape
    /// orientation is allowed again.
    private func repairSafeArea(of root: UIViewController) {
      let orientations =
        Bundle.main.object(forInfoDictionaryKey: "UISupportedInterfaceOrientations") as? [String]
        ?? []
      guard orientations.contains(where: { $0.hasPrefix("UIInterfaceOrientationLandscape") }),
        let window = root.view.window, window.windowScene != nil,
        window.rootViewController === root
      else { return }
      window.rootViewController = nil
      window.rootViewController = root
    }

    func fitKeyboard(_ webview: WKWebView) {
      self.webview = webview
      keyboard = KeyboardFit(webview)
    }

    /// Touch feedback, played from Ferry's view (iOS follows the System Haptics setting).
    func haptic(_ kind: String) {
      guard let view = root()?.view else { return }
      switch kind {
      case "confirm":
        UINotificationFeedbackGenerator(view: view).notificationOccurred(.success)
      case "reject":
        UINotificationFeedbackGenerator(view: view).notificationOccurred(.error)
      default:
        UISelectionFeedbackGenerator(view: view).selectionChanged()
      }
    }

    // ------------------------------------------------------------- utilities

    /// The device identity must never move to another iPhone with a backup or a restore, or
    /// two phones would answer to the same links. Partial downloads don't belong in backups
    /// either.
    private func excludeFromBackup() {
      guard let id = Bundle.main.bundleIdentifier else { return }
      var dir = URL.applicationSupportDirectory.appending(path: id, directoryHint: .isDirectory)
      do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
      } catch {
        Logger.error("could not exclude Ferry's data from backups: \(error)")
      }
    }

    private func presentShareSheet(items: [Any], subject: String?) async throws {
      let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
      if let subject { sheet.setValue(subject, forKey: "subject") }
      try await present(sheet)
    }

    private func present(_ controller: UIViewController) async throws {
      let presenter = try presenter()
      // iPad shows sheets as popovers, which need an anchor.
      controller.popoverPresentationController?.sourceView = presenter.view
      await withCheckedContinuation { done in
        presenter.present(controller, animated: true) { done.resume() }
      }
    }

    /// The view controller on top, to present sheets from.
    private func presenter() throws -> UIViewController {
      guard var top = root() else {
        throw FerryError("Ferry isn't on screen.")
      }
      while let presented = top.presentedViewController, !presented.isBeingDismissed {
        top = presented
      }
      return top
    }
  }

  /// Quick Look's data source for a single file.
  @MainActor
  private final class PreviewSource: NSObject, QLPreviewControllerDataSource {
    let url: URL
    init(_ url: URL) { self.url = url }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int)
      -> any QLPreviewItem
    {
      url as NSURL
    }
  }
#endif
