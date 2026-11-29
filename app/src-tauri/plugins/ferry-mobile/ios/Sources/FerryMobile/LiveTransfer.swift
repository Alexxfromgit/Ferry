#if os(iOS)
  import ActivityKit
  import FerryMobileCore
  import Tauri

  /// Ferry's one Live Activity: started when something transfers or a share is on, updated as
  /// that changes, ended when nothing is left. People can turn Live Activities off for Ferry
  /// in Settings; then this does nothing.
  @MainActor
  final class LiveTransfer {
    private typealias TransferActivity = Activity<TransferActivityAttributes>

    /// The running activity's ID. The activity itself isn't Sendable, so the updates (which
    /// ActivityKit runs off the main actor) look it up by ID.
    private var activityID: String?
    private var shown: TransferActivityAttributes.ContentState?
    /// The last update sent, which the next one waits for, so they arrive in order.
    private var pending: Task<Void, Never>?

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
      let content = ActivityContent(state: state, staleDate: nil)
      if let id = activityID, TransferActivity.activities.contains(where: {
        $0.id == id && $0.activityState == .active
      }) {
        return enqueue { await Self.update(id, to: content) }
      }
      guard ActivityAuthorizationInfo().areActivitiesEnabled else { return pending }
      do {
        activityID =
          try TransferActivity.request(
            attributes: TransferActivityAttributes(), content: content, pushType: nil
          ).id
      } catch {
        // Only an app on screen may start one; the next update while it is tries again.
        Logger.error("could not start the Live Activity: \(error)")
        shown = nil
      }
      return pending
    }

    private func end() {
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
