import ActivityKit
import AppIntents
import FerryMobileCore
import SwiftUI
import WidgetKit

/// Ferry's widget extension: only the Live Activity that shows transfers and shares on the Lock
/// Screen and in the Dynamic Island. The app starts and updates it (`LiveTransfer.swift` in the
/// ferry-mobile plugin).
@main
struct FerryWidgets: WidgetBundle {
  var body: some Widget {
    TransferLiveActivity()
  }
}

struct TransferLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: TransferActivityAttributes.self) { context in
      LockScreenView(state: shown(context))
        .padding(16)
        .activityBackgroundTint(Color.night.opacity(0.88))
        .activitySystemActionForegroundColor(.ferryMagenta)
    } dynamicIsland: { context in
      let state = shown(context)
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Glyph(state: state).font(.title2).padding(.leading, 6)
        }
        DynamicIslandExpandedRegion(.trailing) {
          TrailingStatus(state: state).font(.headline).padding(.trailing, 6)
        }
        DynamicIslandExpandedRegion(.center) {
          Text(state.title).font(.headline).lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          Details(state: state).padding(.horizontal, 6)
        }
      } compactLeading: {
        Glyph(state: state)
      } compactTrailing: {
        CompactStatus(state: state)
      } minimal: {
        MinimalStatus(state: state)
      }
      .keylineTint(.ferryMagenta)
    }
  }
}

// ------------------------------------------------------------------------- views

typealias State = TransferActivityAttributes.ContentState

/// What to show. Ferry renews its state every few minutes while it runs (LiveTransfer.swift);
/// a stale one means Ferry was ended (closed from the app switcher, or deleted), so the
/// activity no longer shows a share or a download that has stopped, or a Stop button that
/// can't do anything now.
private func shown(_ context: ActivityViewContext<TransferActivityAttributes>) -> State {
  guard context.isStale else { return context.state }
  return State(
    title: "Ferry isn't running",
    text: context.state.sharing
      ? "Open Ferry so others can keep downloading." : "Open Ferry to carry on.",
    progress: nil, sharing: context.state.sharing, paused: true)
}

/// Ferry's mark: the ferry, or a pause sign once iOS paused the app.
private struct Glyph: View {
  let state: State
  var body: some View {
    Image(systemName: state.paused ? "pause.circle.fill" : "ferry.fill")
      .foregroundStyle(state.paused ? Color.secondary : Color.ferryMagenta)
      .accessibilityLabel(state.paused ? "Ferry paused" : "Ferry")
  }
}

/// The compact island's right side: the countdown, the progress, or that sharing is on.
private struct CompactStatus: View {
  let state: State
  var body: some View {
    if state.paused {
      Image(systemName: "pause.fill").foregroundStyle(.secondary)
    } else if let until = state.pausesAt {
      Countdown(until: until).frame(maxWidth: 44).foregroundStyle(Color.ferryMagenta)
    } else if let progress = state.progress {
      Ring(progress: progress)
    } else {
      Image(systemName: "antenna.radiowaves.left.and.right").foregroundStyle(Color.ferryMagenta)
        .accessibilityLabel("Sharing")
    }
  }
}

/// When another app's activity shares the island: one symbol or ring.
private struct MinimalStatus: View {
  let state: State
  var body: some View {
    if let progress = state.progress, !state.paused {
      Ring(progress: progress)
    } else {
      Glyph(state: state)
    }
  }
}

private struct TrailingStatus: View {
  let state: State
  var body: some View {
    if state.paused {
      EmptyView()
    } else if let until = state.pausesAt {
      Countdown(until: until).frame(maxWidth: 56).foregroundStyle(Color.ferryMagenta)
    } else if let progress = state.progress {
      Text("\(progress)%").monospacedDigit().lineLimit(1).fixedSize()
    }
  }
}

/// The line, bar and button under the title.
private struct Details: View {
  let state: State
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(state.text).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
      if let progress = state.progress, !state.paused {
        ProgressView(value: Double(progress), total: 100).tint(.ferryMagenta)
      }
      if state.pausesAt != nil, !state.paused {
        Label("Keep Ferry open so others can keep downloading.", systemImage: "hourglass")
          .font(.caption).foregroundStyle(.secondary)
      }
      if state.sharing, !state.paused {
        Button(intent: StopSharingIntent()) {
          Label("Stop sharing", systemImage: "stop.fill").frame(maxWidth: .infinity)
        }
        .tint(.ferryMagenta)
        .buttonStyle(.borderedProminent)
      }
    }
  }
}

/// The Lock Screen banner.
private struct LockScreenView: View {
  let state: State
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 10) {
        Glyph(state: state).font(.title2)
        Text(state.title).font(.headline).lineLimit(1)
        Spacer(minLength: 8)
        TrailingStatus(state: state).font(.headline)
      }
      Details(state: state)
    }
    .foregroundStyle(.white)
  }
}

private struct Ring: View {
  let progress: Int
  var body: some View {
    ProgressView(value: Double(progress), total: 100)
      .progressViewStyle(.circular)
      .tint(.ferryMagenta)
      .accessibilityLabel("\(progress) percent")
  }
}

/// Seconds left until iOS pauses Ferry, counting down on its own.
private struct Countdown: View {
  let until: Date
  var body: some View {
    Text(timerInterval: Date.now...max(until, Date.now), countsDown: true)
      .monospacedDigit()
      .multilineTextAlignment(.trailing)
  }
}

// ----------------------------------------------------------------------- actions

/// Stop sharing from the Live Activity, without opening Ferry. It runs in this extension and
/// tells the app, which turns its shares off now if it is running, or when it next opens.
struct StopSharingIntent: AppIntent {
  static let title: LocalizedStringResource = "Stop Sharing"
  static let description = IntentDescription("Turns off Ferry's shares.")
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    FerryShared.requestStopSharing()
    return .result()
  }
}

extension Color {
  /// Ferry's magenta (`--magenta` in the app's CSS).
  static let ferryMagenta = Color(red: 1, green: 45 / 255, blue: 149 / 255)
  /// Ferry's night background (`--night`).
  static let night = Color(red: 8 / 255, green: 6 / 255, blue: 11 / 255)
}
