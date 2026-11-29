import Foundation

#if canImport(ActivityKit) && os(iOS)
  import ActivityKit

  /// The Live Activity (Lock Screen and Dynamic Island) that shows what Ferry is doing: the iOS
  /// counterpart of Android's transfer notification. The app starts and updates it; the widget
  /// extension (`gen/apple/FerryLiveActivity`) draws it. Both build this file, so they agree on
  /// the type.
  public struct TransferActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
      public var title: String
      public var text: String
      /// Percent done, or `nil` when there is no progress to show (only sharing, or preparing).
      public var progress: Int?
      /// Shares are on, so the activity offers Stop sharing.
      public var sharing: Bool
      /// When iOS will pause Ferry in the background, while it counts down.
      public var pausesAt: Date?
      /// iOS paused Ferry: nothing transfers until it is opened again.
      public var paused: Bool

      public init(
        title: String, text: String, progress: Int?, sharing: Bool, pausesAt: Date? = nil,
        paused: Bool = false
      ) {
        self.title = title
        self.text = text
        self.progress = progress
        self.sharing = sharing
        self.pausesAt = pausesAt
        self.paused = paused
      }
    }

    public init() {}
  }
#endif

/// What Ferry's app and its extensions share.
public enum FerryShared {
  /// The App Group of the app and its extensions.
  public static let appGroup = "group.com.xenvaultinteractive.ferry"

  /// The notification that iOS paused Ferry with shares on.
  public static let pausedNotificationID = "ferry-background-ended"
  /// Notifications from the share extension that files are ready (one per batch).
  public static let readyNotificationPrefix = "ferry-ready-"

  /// Whether a notification only asks the person to open Ferry, so it says nothing once Ferry
  /// is open. ("Download complete" isn't one of them: it says what happened.)
  public static func asksToOpenFerry(_ identifier: String) -> Bool {
    identifier == pausedNotificationID || identifier.hasPrefix(readyNotificationPrefix)
  }

  /// Posted (as a Darwin notification) when Stop sharing is tapped outside the app.
  public static let stopSharingNotification = "com.xenvaultinteractive.ferry.app.stop-sharing"
  private static let stopSharingKey = "stopSharingRequestedAt"

  private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

  /// Ask Ferry to turn its shares off: right away if it is running, or when it next opens.
  public static func requestStopSharing(now: Date = .now) {
    defaults?.set(now.timeIntervalSince1970, forKey: stopSharingKey)
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(),
      CFNotificationName(stopSharingNotification as CFString), nil, nil, true)
  }

  /// Whether Stop sharing was asked for since the last call, which clears the request.
  public static func takeStopSharingRequest() -> Bool {
    guard let defaults, defaults.object(forKey: stopSharingKey) != nil else { return false }
    defaults.removeObject(forKey: stopSharingKey)
    return true
  }
}
