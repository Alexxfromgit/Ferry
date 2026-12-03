// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import SwiftUI
  import UIKit

  /// What the page asks the tab bar to show (Rust's `Chrome`).
  struct ChromeArgs: Decodable, Sendable {
    let view: String
    let badges: [BadgeArgs]
    let visible: Bool
    let minimized: Bool
  }

  struct BadgeArgs: Decodable, Sendable, Equatable {
    let view: String
    let count: String
    let text: String
  }

  /// One of Ferry's three tabs. `id` is the page's name for it.
  struct ChromeTab: Identifiable {
    let id: String
    let title: String
    let symbol: String

    /// In the page's order.
    static let all = [
      ChromeTab(id: "send", title: "Send", symbol: "paperplane"),
      ChromeTab(id: "receive", title: "Receive", symbol: "tray.and.arrow.down"),
      ChromeTab(id: "settings", title: "Settings", symbol: "gearshape"),
    ]
  }

  /// The tab bar's state. The page owns it (through `setChrome`); a tap changes the selection
  /// right away and tells the page, which answers with the same view.
  @MainActor @Observable
  final class ChromeModel {
    var selection = "receive"
    var badges: [String: BadgeArgs] = [:]
    /// Hidden until the page first says otherwise, so it doesn't show over the intro.
    var visible = false
    var minimized = false
    /// Taps per tab, for the symbol's bounce.
    var taps: [String: Int] = [:]
    @ObservationIgnored var onSelect: (String) -> Void = { _ in }

    /// The open tab, tapped again, is reported too: the page goes back to its top.
    func select(_ id: String) {
      taps[id, default: 0] += 1
      selection = id
      onSelect(id)
    }

    func apply(_ args: ChromeArgs) {
      selection = args.view
      badges = Dictionary(args.badges.map { ($0.view, $0) }, uniquingKeysWith: { _, last in last })
      visible = args.visible
      minimized = args.minimized
    }
  }

  extension Color {
    static let ferryMagenta = Color(red: 1, green: 45 / 255, blue: 149 / 255)
  }

  extension UIColor {
    static let ferryMagenta = UIColor(red: 1, green: 45 / 255, blue: 149 / 255, alpha: 1)
  }

  /// Ferry's tab bar on iPhone: a floating Liquid Glass capsule over the page, as iOS 26 draws
  /// its own. It shrinks to its icons while the page scrolls down.
  struct ChromeBar: View {
    let model: ChromeModel
    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
      GlassEffectContainer {
        HStack(spacing: 0) {
          ForEach(ChromeTab.all) { tab in
            item(tab)
          }
        }
        .padding(4)
        // A touch of darkness in the glass, so the words stay legible over bright content
        // (a ticket's magenta band, the paper).
        .glassEffect(.regular.tint(.black.opacity(0.28)).interactive(), in: .capsule)
      }
      .opacity(model.visible ? 1 : 0)
      .offset(y: model.visible || reduceMotion ? 0 : 28)
      .scaleEffect(model.visible || reduceMotion ? 1 : 0.94)
      .animation(
        reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.18),
        value: model.visible)
      .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2), value: model.selection)
      .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.15), value: model.minimized)
      .sensoryFeedback(.selection, trigger: model.taps)
      // VoiceOver reads it as a tab bar: "Send, tab, 1 of 3".
      .accessibilityElement(children: .contain)
      .accessibilityAddTraits(.isTabBar)
      .accessibilityHidden(!model.visible)
      .environment(\.colorScheme, .dark)
    }

    private func item(_ tab: ChromeTab) -> some View {
      let selected = model.selection == tab.id
      let badge = model.badges[tab.id]
      return Button {
        model.select(tab.id)
      } label: {
        VStack(spacing: 2) {
          Image(systemName: tab.symbol)
            .symbolVariant(selected ? .fill : .none)
            .font(.system(size: 19, weight: .semibold))
            // The open tab's icon takes Ferry's colour; its words stay white, which read over
            // anything the glass shows (magenta on a ticket's magenta band wouldn't).
            .foregroundStyle(selected ? Color.ferryMagenta : Color.primary)
            .symbolEffect(.bounce, value: reduceMotion ? 0 : model.taps[tab.id, default: 0])
            .frame(height: 24)
            .overlay(alignment: .topTrailing) {
              if let badge {
                BadgeView(count: badge.count)
                  .offset(x: 12, y: -6)
                  .transition(.scale.combined(with: .opacity))
              }
            }
          if !model.minimized {
            Text(tab.title)
              .font(.system(size: 10, weight: .semibold))
              .lineLimit(1)
              .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .top)))
          }
        }
        .foregroundStyle(Color.primary)
        .frame(width: model.minimized ? 52 : 78, height: model.minimized ? 44 : 54)
        .background {
          if selected {
            Capsule()
              .fill(.white.opacity(0.16))
              .matchedGeometryEffect(id: "pill", in: pill)
          }
        }
        .contentShape(.capsule)
      }
      .buttonStyle(.plain)
      // The UI tests and VoiceOver find tabs by these words; the count is read after them.
      .accessibilityLabel(tab.title)
      .accessibilityValue(badge?.text ?? "")
      .accessibilityAddTraits(selected ? .isSelected : [])
      // The words are small: held down with large text on, they show enlarged.
      .accessibilityShowsLargeContentViewer {
        Label(tab.title, systemImage: tab.symbol)
      }
    }
  }

  private struct BadgeView: View {
    let count: String

    var body: some View {
      Text(count)
        .font(.system(size: 11, weight: .bold, design: .rounded))
        .monospacedDigit()
        .contentTransition(.numericText())
        .foregroundStyle(.white)
        .padding(.horizontal, 5)
        .frame(minWidth: 18, minHeight: 18)
        .background(Capsule().fill(Color.ferryMagenta))
        .fixedSize()
    }
  }

  /// Puts the tab bar over Tauri's web view. The hosting view is only as big as the bar, so
  /// touches anywhere else still reach the page.
  @MainActor
  final class ChromeHost {
    let model = ChromeModel()
    private var host: UIHostingController<ChromeBar>?
    private var statusBar: StatusBarTap?

    var installed: Bool { host != nil }

    /// Puts the bar over `parent`'s view; a tap on the status bar then scrolls the page, whose
    /// own scroll view is `page`, to the top.
    func install(in parent: UIViewController, page: UIScrollView?) {
      guard host == nil, let container = parent.view else { return }
      let host = UIHostingController(rootView: ChromeBar(model: model))
      host.sizingOptions = .intrinsicContentSize
      // The bar places itself; SwiftUI mustn't pad it for the home indicator as well.
      host.safeAreaRegions = []
      host.view.backgroundColor = .clear
      host.view.isUserInteractionEnabled = false
      host.overrideUserInterfaceStyle = .dark
      parent.addChild(host)
      container.addSubview(host.view)
      host.view.translatesAutoresizingMaskIntoConstraints = false
      // As iOS's own floating tab bar: down into the home indicator's band, and clear of the
      // screen's edge on phones without one.
      let inBand = host.view.bottomAnchor.constraint(
        equalTo: container.safeAreaLayoutGuide.bottomAnchor, constant: 12)
      inBand.priority = .defaultHigh
      NSLayoutConstraint.activate([
        host.view.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        inBand,
        host.view.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -12),
      ])
      host.didMove(toParent: parent)
      self.host = host
      // System sheets, pickers and alerts take Ferry's colour.
      container.window?.tintColor = .ferryMagenta
      if let page {
        statusBar = StatusBarTap(in: container, replacing: page) { [model] in
          // As a tap on the open tab, without its bounce and haptic.
          model.onSelect(model.selection)
        }
      }
    }

    func apply(_ args: ChromeArgs) {
      model.apply(args)
      host?.view.isUserInteractionEnabled = args.visible
    }
  }

  /// A tap on the status bar scrolls to the top, as in any iOS app. iOS sends it to a scroll
  /// view, but Ferry's page scrolls inside the web view (its content area), not the web view's
  /// own scroll view; so the web view's gives the tap up, and a scroll view of one point, under
  /// everything, takes it and passes it on instead of scrolling itself.
  final class StatusBarTap: NSObject, UIScrollViewDelegate {
    private let proxy = UIScrollView()
    private let onTap: () -> Void

    init(in container: UIView, replacing page: UIScrollView, onTap: @escaping () -> Void) {
      self.onTap = onTap
      super.init()
      page.scrollsToTop = false
      proxy.scrollsToTop = true
      proxy.delegate = self
      proxy.backgroundColor = .clear
      proxy.showsVerticalScrollIndicator = false
      proxy.frame = CGRect(x: 0, y: 0, width: container.bounds.width, height: 1)
      proxy.autoresizingMask = [.flexibleWidth]
      // Not at its top, or iOS would have nothing to ask it to do.
      proxy.contentSize = CGSize(width: 1, height: 2)
      proxy.contentOffset = CGPoint(x: 0, y: 1)
      container.insertSubview(proxy, at: 0)
    }

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
      onTap()
      return false
    }
  }
#endif
