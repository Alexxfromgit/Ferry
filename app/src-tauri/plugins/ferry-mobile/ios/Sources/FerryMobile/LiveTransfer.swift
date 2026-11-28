#if os(iOS)
  import ActivityKit
  import FerryMobileCore
  import Tauri

  /// Ferry's one Live Activity: started when something transfers or a share is on, updated as
  /// that changes, ended when nothing is left. People can turn Live Activities off for Ferry
  /// in Settings; then this does nothing.
  @MainActor
  final class LiveTransfer {
    private var activity: Activity<TransferActivityAttributes>?
    private var shown: TransferActivityAttributes.ContentState?

    func show(_ state: TransferActivityAttributes.ContentState?) {
      guard state != shown else { return }
      shown = state
      guard let state else {
        end()
        return
      }
      let content = ActivityContent(state: state, staleDate: nil)
      if let activity, activity.activityState == .active {
        Task { await activity.update(content) }
        return
      }
      guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
      do {
        activity = try Activity.request(
          attributes: TransferActivityAttributes(), content: content, pushType: nil)
      } catch {
        // Only an app on screen may start one; the next update while it is tries again.
        Logger.error("could not start the Live Activity: \(error)")
        shown = nil
      }
    }

    private func end() {
      guard let activity else { return }
      self.activity = nil
      Task { await activity.end(nil, dismissalPolicy: .immediate) }
    }

    /// Activities left over from an earlier run, which no longer say anything true.
    func endLeftovers() {
      for activity in Activity<TransferActivityAttributes>.activities {
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
      }
    }
  }
#endif
