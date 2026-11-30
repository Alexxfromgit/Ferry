// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import BackgroundTasks
  import Tauri

  /// Lets a download that was started in Ferry carry on after Ferry leaves the screen, with
  /// iOS 26's continued processing: iOS shows the progress itself and the person can cancel it
  /// there. Without it, iOS pauses Ferry about 30 seconds after it leaves the screen. If iOS
  /// ends the task early, the download picks up where it stopped when Ferry is opened again.
  @MainActor
  final class ContinuedDownload {
    /// Listed under BGTaskSchedulerPermittedIdentifiers in Info.ios.plist; it starts with the
    /// app's bundle ID, as iOS requires.
    static let identifier = "com.xenvaultinteractive.ferry.app.download"

    private var task: BGContinuedProcessingTask?
    /// Asked for this download already (iOS said yes or no); not again until it ends.
    private var submitted = false
    private var latest: TransferStatus?
    /// Called when iOS stops carrying the download on, for whatever reason. It returns what it
    /// started (a notification, a Live Activity update), which finishes before iOS is told the
    /// task is done: then Ferry may be suspended at once.
    private let onEnd: @MainActor () -> Task<Void, Never>?

    /// Whether iOS is running the download in the background now.
    var isRunning: Bool { task != nil }

    init(onEnd: @escaping @MainActor () -> Task<Void, Never>?) {
      self.onEnd = onEnd
      let registered = BGTaskScheduler.shared.register(
        forTaskWithIdentifier: Self.identifier, using: .main
      ) { [weak self] task in
        MainActor.assumeIsolated {
          guard let self, let task = task as? BGContinuedProcessingTask else {
            task.setTaskCompleted(success: false)
            return
          }
          self.began(task)
        }
      }
      if !registered { Logger.error("could not register the background download task") }
    }

    /// Follow what Ferry is doing: ask iOS to keep a download going, keep the progress it shows
    /// current, and finish once nothing downloads.
    func update(_ status: TransferStatus?, downloading: Bool) {
      latest = downloading ? status : nil
      guard downloading, let status else {
        finish(success: true)
        return
      }
      if let task {
        show(status, on: task)
      } else if !submitted {
        submit(status)
      }
    }

    private func submit(_ status: TransferStatus) {
      let request = BGContinuedProcessingTaskRequest(
        identifier: Self.identifier, title: status.title, subtitle: status.text)
      // Only when it can start now: a download the person just started, not one hours later.
      request.strategy = .fail
      // Once per download: when iOS declines (or can't, as in the simulator), it stays declined.
      submitted = true
      do {
        try BGTaskScheduler.shared.submit(request)
      } catch {
        Logger.error("could not ask iOS to keep the download going: \(error)")
      }
    }

    private func began(_ task: BGContinuedProcessingTask) {
      self.task = task
      task.progress.totalUnitCount = 100
      task.expirationHandler = { [weak self] in
        // Stopped by the person or by iOS: the download continues when Ferry is next opened.
        MainActor.assumeIsolated { self?.finish(success: false) }
      }
      if let latest { show(latest, on: task) } else { finish(success: true) }
    }

    private func show(_ status: TransferStatus, on task: BGContinuedProcessingTask) {
      task.updateTitle(status.title, subtitle: status.text)
      task.progress.completedUnitCount = Int64(status.progress ?? 0)
    }

    private func finish(success: Bool) {
      if latest == nil { submitted = false }
      guard let task else { return }
      self.task = nil
      if success { task.progress.completedUnitCount = task.progress.totalUnitCount }
      let pending = onEnd()
      Task {
        await pending?.value
        task.setTaskCompleted(success: success)
      }
    }
  }
#endif
