// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import UIKit

  /// Where Ferry stands with iOS's background time.
  enum BackgroundPhase: Equatable {
    /// On screen, or in the background with nothing to keep running.
    case active
    /// In the background, running until about `until` (`nil` when iOS doesn't say).
    case running(until: Date?)
    /// iOS paused Ferry: nothing transfers until it is opened again.
    case paused
  }

  /// Keeps Ferry running for the time iOS allows after it leaves the screen, while something is
  /// transferring or a share is on. iOS gives an app about 30 seconds; then it is suspended and
  /// can't be reached until it is opened again. Each change of phase is reported.
  @MainActor
  final class Background {
    private(set) var status: TransferStatus?
    private(set) var phase: BackgroundPhase = .active
    private var task: UIBackgroundTaskIdentifier = .invalid
    /// Shows the pause a little before iOS suspends Ferry, while there's still time to.
    private var pauseSoon: Task<Void, Never>?
    /// Reports a change of phase, returning what it started (a Live Activity update, a
    /// notification), which has to finish before Ferry is suspended.
    private let onChange: @MainActor (BackgroundPhase) -> Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []

    /// How long before the end of the background time the pause is shown.
    private static let pauseLead: TimeInterval = 5

    init(onChange: @escaping @MainActor (BackgroundPhase) -> Task<Void, Never>?) {
      self.onChange = onChange
      let center = NotificationCenter.default
      observers = [
        center.addObserver(
          forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
          MainActor.assumeIsolated { self?.enteredBackground() }
        },
        center.addObserver(
          forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
          MainActor.assumeIsolated {
            self?.end()
            self?.set(.active)
          }
        },
      ]
    }

    func update(_ status: TransferStatus?) {
      self.status = status
      guard status == nil else { return }
      pauseSoon?.cancel()
      pauseSoon = nil
      // Ending the Live Activity has to reach iOS before the background time is given back,
      // or Ferry may be suspended first and leave the activity behind.
      guard phase != .paused, let ending = set(.active) else {
        end()
        return
      }
      let task = self.task
      Task { [weak self] in
        await ending.value
        // Unless something started again meanwhile, or the task ended already.
        if self?.status == nil, self?.task == task { self?.end() }
      }
    }

    private func enteredBackground() {
      guard status != nil, task == .invalid else { return }
      task = UIApplication.shared.beginBackgroundTask(withName: "Ferry transfers") { [weak self] in
        MainActor.assumeIsolated { self?.expired() }
      }
      // A few minutes at most; anything longer means iOS isn't counting (as in the simulator).
      let remaining = UIApplication.shared.backgroundTimeRemaining
      guard remaining < 600 else {
        set(.running(until: nil))
        return
      }
      // The countdown ends when the pause is shown.
      let left = max(0, remaining - Self.pauseLead)
      set(.running(until: Date.now.addingTimeInterval(left)))
      pauseSoon = Task { [weak self] in
        try? await Task.sleep(for: .seconds(left))
        guard !Task.isCancelled else { return }
        self?.set(.paused)
      }
    }

    /// iOS is ending the background time, possibly early: show the pause if that hasn't
    /// happened yet, and let go once it has reached the Lock Screen.
    private func expired() {
      // iOS ends an app that still holds the task once this handler returns, so it is ended
      // right here unless a last update has to go out first.
      guard let showing = set(.paused) else {
        end()
        return
      }
      let task = self.task
      Task { [weak self] in
        await showing.value
        // Unless Ferry came back on screen meanwhile, which ended the task already.
        if self?.task == task { self?.end() }
      }
    }

    @discardableResult
    private func set(_ phase: BackgroundPhase) -> Task<Void, Never>? {
      guard phase != self.phase else { return nil }
      self.phase = phase
      return onChange(phase)
    }

    private func end() {
      pauseSoon?.cancel()
      pauseSoon = nil
      guard task != .invalid else { return }
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
  }
#endif
