// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import ActivityKit
  import FerryMobileCore
  import Foundation
  import Tauri
  import UIKit

  /// Ferry's one Live Activity: started when something transfers or a share is on, updated as
  /// that changes, ended when nothing is left. People can turn Live Activities off for Ferry
  /// in Settings; then this does nothing.
  ///
  /// An activity outlives Ferry when Ferry is ended without warning (closed from the app
  /// switcher, or deleted), and nothing in Ferry runs then to end it. So each update goes
  /// stale after a few minutes and is renewed while Ferry runs; once Ferry stops renewing it,
  /// the activity says that Ferry isn't running instead of showing a share or a download that
  /// has stopped. iOS removes it after its time limit.
  @MainActor
  final class LiveTransfer {
    private typealias TransferActivity = Activity<TransferActivityAttributes>

    /// The running activity. Held for as long as it runs: iOS ends an activity whose app lets
    /// go of it. It isn't Sendable, so the updates (which ActivityKit runs off the main actor)
    /// look it up by `activityID` instead of taking it along.
    private var activity: TransferActivity?
    private var activityID: String?
    private var shown: TransferActivityAttributes.ContentState?
    /// The state to show while no activity could be started yet.
    private var waiting: TransferActivityAttributes.ContentState?
    private var observer: NSObjectProtocol?
    /// Times in a row an activity was discarded right after it started (see `confirm`).
    private var restarts = 0
    /// The last update sent, which the next one waits for, so they arrive in order.
    private var pending: Task<Void, Never>?
    /// Renews the shown state, so it doesn't go stale while Ferry runs.
    private var renewal: Task<Void, Never>?

    /// How long an update stays current, and how often a running Ferry renews it.
    private static let staleAfter: TimeInterval = 5 * 60
    private static let renewEvery: Duration = .seconds(2 * 60)

    /// Show `state`, or end the activity for `nil`. Returns the update, for when Ferry is about
    /// to be suspended and has to wait for it to reach the Lock Screen.
    @discardableResult
    func show(_ state: TransferActivityAttributes.ContentState?) -> Task<Void, Never>? {
      waiting = nil
      guard state != shown else { return pending }
      shown = state
      guard let state else {
        end()
        return pending
      }
      let content = Self.content(state)
      if let id = activityID, TransferActivity.activities.contains(where: {
        $0.id == id && $0.activityState == .active
      }) {
        keepRenewing()
        return enqueue { await Self.update(id, to: content) }
      }
      guard ActivityAuthorizationInfo().areActivitiesEnabled else { return pending }
      // Only an active app may start one. Asked while Ferry is still launching, iOS starts the
      // activity and then discards it a moment later; it starts once Ferry is active.
      guard UIApplication.shared.applicationState == .active else {
        shown = nil
        waiting = state
        return pending
      }
      do {
        let started = try TransferActivity.request(
          attributes: TransferActivityAttributes(), content: content, pushType: nil)
        activity = started
        activityID = started.id
        keepRenewing()
        confirm(started.id)
      } catch {
        // Only an app on screen may start one, and at launch Ferry asks before it is: it
        // tries again once it is active, or with the next update.
        Logger.error("could not start the Live Activity: \(error)")
        shown = nil
        waiting = state
      }
      return pending
    }

    /// Try again to start the activity that couldn't be started before Ferry was active.
    func retryWhenActive() {
      observer = NotificationCenter.default.addObserver(
        forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated {
          guard let self, let state = self.waiting else { return }
          self.show(state)
        }
      }
    }

    /// iOS sometimes discards an activity a moment after starting it, around the time Ferry
    /// opens. Check that it is still there, and start it again (a few times at most).
    private func confirm(_ id: String) {
      Task { [weak self] in
        try? await Task.sleep(for: .seconds(1))
        guard let self, self.activityID == id, let state = self.shown else { return }
        let running = TransferActivity.activities.contains {
          $0.id == id && $0.activityState == .active
        }
        if running {
          self.restarts = 0
          return
        }
        guard self.restarts < 3 else { return }
        self.restarts += 1
        self.renewal?.cancel()
        self.renewal = nil
        self.activity = nil
        self.activityID = nil
        self.shown = nil
        self.show(state)
      }
    }

    private func end() {
      renewal?.cancel()
      renewal = nil
      guard let id = activityID else { return }
      activityID = nil
      let ending = activity
      activity = nil
      let ended = enqueue { await Self.end(id) }
      // Held (on the main actor) until it has ended.
      Task {
        await ended.value
        withExtendedLifetime(ending) {}
      }
    }

    /// Activities left over from an earlier run, which no longer say anything true.
    func endLeftovers() {
      let ids = TransferActivity.activities.map(\.id)
      enqueue {
        for id in ids { await Self.end(id) }
      }
    }

    private static func content(
      _ state: TransferActivityAttributes.ContentState
    ) -> ActivityContent<TransferActivityAttributes.ContentState> {
      ActivityContent(state: state, staleDate: Date.now.addingTimeInterval(staleAfter))
    }

    /// Send the shown state again every few minutes, with a later stale date. While iOS has
    /// Ferry suspended this waits, and it catches up when Ferry runs again.
    private func keepRenewing() {
      guard renewal == nil else { return }
      renewal = Task { [weak self] in
        while !Task.isCancelled {
          try? await Task.sleep(for: Self.renewEvery)
          guard !Task.isCancelled, let self else { return }
          guard let id = self.activityID, let state = self.shown else {
            // Nothing to renew: let the next activity start renewing again.
            self.renewal = nil
            return
          }
          let content = Self.content(state)
          self.enqueue { await Self.update(id, to: content) }
        }
      }
    }

    @discardableResult
    private func enqueue(_ work: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
      let previous = pending
      let task = Task {
        await previous?.value
        await work()
      }
      pending = task
      return task
    }

    private nonisolated static func update(
      _ id: String, to content: ActivityContent<TransferActivityAttributes.ContentState>
    ) async {
      await TransferActivity.activities.first { $0.id == id }?.update(content)
    }

    private nonisolated static func end(_ id: String) async {
      await TransferActivity.activities.first { $0.id == id }?.end(nil, dismissalPolicy: .immediate)
    }
  }
#endif
