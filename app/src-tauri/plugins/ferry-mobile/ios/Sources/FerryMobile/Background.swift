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
    private let onChange: @MainActor (BackgroundPhase) -> Void
    private var observers: [NSObjectProtocol] = []

    init(onChange: @escaping @MainActor (BackgroundPhase) -> Void) {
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
      if status == nil {
        end()
        if phase != .paused { set(.active) }
      }
    }

    private func enteredBackground() {
      guard status != nil, task == .invalid else { return }
      task = UIApplication.shared.beginBackgroundTask(withName: "Ferry transfers") { [weak self] in
        MainActor.assumeIsolated {
          self?.set(.paused)
          self?.end()
        }
      }
      // A few minutes at most; anything longer means iOS isn't counting (as in the simulator).
      let remaining = UIApplication.shared.backgroundTimeRemaining
      set(.running(until: remaining < 600 ? Date.now.addingTimeInterval(remaining) : nil))
    }

    private func set(_ phase: BackgroundPhase) {
      guard phase != self.phase else { return }
      self.phase = phase
      onChange(phase)
    }

    private func end() {
      guard task != .invalid else { return }
      UIApplication.shared.endBackgroundTask(task)
      task = .invalid
    }
  }
#endif
