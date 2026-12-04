// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import UIKit
  import WebKit

  /// Fits the web view above the keyboard, as a native app's layout does.
  ///
  /// Left alone, WKWebView keeps its size under the keyboard and scrolls the whole page up to
  /// show the field being typed in. Ferry's page doesn't scroll as a whole (its content area
  /// does), so that pushes its top bar and title under the status bar. Made shorter instead,
  /// the page lays itself out in the space left: sheets sit on the keyboard, and the content
  /// area scrolls the field into view.
  @MainActor
  final class KeyboardFit {
    private weak var webview: WKWebView?

    init(_ webview: WKWebView) {
      self.webview = webview
      let center = NotificationCenter.default
      center.addObserver(
        forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main
      ) { [weak self] note in
        let change = KeyboardChange(note)
        MainActor.assumeIsolated { self?.fit(change) }
      }
      center.addObserver(
        forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main
      ) { [weak self] note in
        var change = KeyboardChange(note)
        change.end = nil
        MainActor.assumeIsolated { self?.fit(change) }
      }
    }

    private func fit(_ change: KeyboardChange) {
      guard let webview, let container = webview.superview else { return }
      var overlap: CGFloat = 0
      if let end = change.end {
        // The keyboard's frame is in its screen's coordinates. The window fills the screen on
        // an iPhone, but on an iPad Ferry runs in a phone-sized window somewhere on it.
        let keyboard =
          if let screen = container.window?.windowScene?.screen {
            container.convert(end, from: screen.coordinateSpace)
          } else {
            container.convert(end, from: nil)
          }
        // Only a keyboard along the bottom takes room; a floating one on an iPad sits over the
        // page, as over any app.
        if keyboard.intersects(container.bounds), keyboard.maxY >= container.bounds.maxY - 1 {
          overlap = max(0, container.bounds.maxY - keyboard.minY)
        }
      }
      var frame = container.bounds
      frame.size.height -= overlap
      guard frame != webview.frame else {
        // Nothing to fit (a floating keyboard, say), but WKWebView may still have scrolled the
        // page up to reveal the field.
        webview.scrollView.setContentOffset(.zero, animated: false)
        return
      }
      UIView.animate(
        withDuration: change.duration, delay: 0,
        options: [UIView.AnimationOptions(rawValue: change.curve << 16), .beginFromCurrentState]
      ) {
        webview.frame = frame
      }
      // The page now fits; undo the scroll WKWebView made to reveal the field.
      webview.scrollView.setContentOffset(.zero, animated: false)
    }
  }

  /// What a keyboard notification says, read before it crosses to the main actor.
  private struct KeyboardChange: Sendable {
    var end: CGRect?
    let duration: TimeInterval
    let curve: UInt

    init(_ note: Notification) {
      let info = note.userInfo
      end = (info?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
      duration = info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval ?? 0.25
      curve = info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
    }
  }
#endif
