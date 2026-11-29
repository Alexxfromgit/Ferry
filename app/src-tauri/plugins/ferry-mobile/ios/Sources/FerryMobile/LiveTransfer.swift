#if os(iOS)
  import ActivityKit
  import FerryMobileCore
  import Foundation
  import Tauri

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

    /// The running activity's ID. The activity itself isn't Sendable, so the updates (which
    /// ActivityKit runs off the main actor) look it up by ID.
    private var activityID: String?
    private var shown: TransferActivityAttributes.ContentState?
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
      do {
        activityID =
          try TransferActivity.request(
            attributes: TransferActivityAttributes(), content: content, pushType: nil
          ).id
        keepRenewing()
      } catch {
        // Only an app on screen may start one; the next update while it is tries again.
        Logger.error("could not start the Live Activity: \(error)")
        shown = nil
      }
      return pending
    }

    private func end() {
      renewal?.cancel()
      renewal = nil
      guard let id = activityID else { return }
      activityID = nil
      enqueue { await Self.end(id) }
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
          guard !Task.isCancelled, let self, let id = self.activityID, let state = self.shown
          else { return }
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
