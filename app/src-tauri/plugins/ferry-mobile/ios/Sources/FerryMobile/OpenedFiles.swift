// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import ObjectiveC
  import UIKit

  /// Files and links that iOS opened Ferry with.
  ///
  /// Ticket files (`.ferry`) that iOS opened in Ferry from Files or another app: when one lives
  /// outside Ferry's container (iCloud Drive, another app's folder), the permission to read it
  /// travels with the URL iOS hands over. Tauri's windowing layer (tao) passes that URL on as a
  /// string, which loses the permission, so Ferry keeps the original URLs here, with access
  /// started, until Rust asks for the file (`Phone.readOpened`).
  @MainActor
  enum OpenedFiles {
    /// Kept URLs by their file path, and whether access to each was started.
    private static var kept: [String: (url: URL, accessing: Bool)] = [:]
    private static var installed = false

    /// Wrap the methods iOS hands opened files to, so each URL is kept before tao sees it. On
    /// iOS 26 Ferry runs on scenes: a running Ferry gets them in `scene(_:openURLContexts:)`, a
    /// Ferry launched by opening one in `scene(_:willConnectTo:options:)`. Without scenes they
    /// come to the app delegate's `application(_:open:options:)`. Call it once Ferry's web view
    /// exists: by then the delegate classes are registered, and the scene isn't connected yet.
    static func install() {
      guard !installed else { return }
      installed = true
      if let scenes: AnyClass = NSClassFromString("TaoSceneDelegate") {
        typealias Open = @convention(c) (AnyObject, Selector, UIScene, NSSet) -> Void
        let open = #selector(UISceneDelegate.scene(_:openURLContexts:))
        before(open, in: scenes) { (original: Open) in
          let wrapper: @convention(block) (AnyObject, UIScene, NSSet) -> Void = {
            delegate, scene, contexts in
            keep(contexts.compactMap { ($0 as? UIOpenURLContext)?.url })
            original(delegate, open, scene, contexts)
          }
          return wrapper
        }
        typealias Connect = @convention(c) (
          AnyObject, Selector, UIScene, UISceneSession, UIScene.ConnectionOptions
        ) -> Void
        let connect = #selector(UISceneDelegate.scene(_:willConnectTo:options:))
        before(connect, in: scenes) { (original: Connect) in
          let wrapper:
            @convention(block) (AnyObject, UIScene, UISceneSession, UIScene.ConnectionOptions) ->
            Void = { delegate, scene, session, options in
              keep(options.urlContexts.map(\.url))
              original(delegate, connect, scene, session, options)
              redeliver(options, to: scene)
            }
          return wrapper
        }
      }
      if let delegate = UIApplication.shared.delegate {
        typealias Open = @convention(c) (AnyObject, Selector, UIApplication, NSURL, NSDictionary)
          -> Bool
        let open = #selector(UIApplicationDelegate.application(_:open:options:))
        before(open, in: type(of: delegate)) { (original: Open) in
          let wrapper: @convention(block) (AnyObject, UIApplication, NSURL, NSDictionary) -> Bool = {
            delegate, application, url, options in
            keep([url as URL])
            return original(delegate, open, application, url, options)
          }
          return wrapper
        }
      }
    }

    /// tao ignores what a launch was opened with (a `.ferry` file, a `ferry://` or web link): hand
    /// it to the scene delegate as if it had come while Ferry ran, once tao has set up.
    private nonisolated static func redeliver(_ options: UIScene.ConnectionOptions, to scene: UIScene) {
      let contexts = options.urlContexts
      let links = options.userActivities.filter {
        $0.activityType == NSUserActivityTypeBrowsingWeb && $0.webpageURL != nil
      }
      guard !contexts.isEmpty || !links.isEmpty else { return }
      let launch = Unchecked((scene, contexts, links))
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          let (scene, contexts, links) = launch.value
          guard let delegate = scene.delegate else { return }
          if !contexts.isEmpty { delegate.scene?(scene, openURLContexts: contexts) }
          for link in links { delegate.scene?(scene, continue: link) }
        }
      }
    }

    /// Replace `selector`'s implementation in `cls` with the block `wrap` makes from the
    /// original one (which the block calls). Nothing happens if `cls` doesn't implement it.
    private static func before<Original>(
      _ selector: Selector, in cls: AnyClass, _ wrap: (Original) -> Any
    ) {
      guard let method = class_getInstanceMethod(cls, selector) else { return }
      let original = unsafeBitCast(method_getImplementation(method), to: Original.self)
      method_setImplementation(method, imp_implementationWithBlock(wrap(original)))
    }

    /// Called by the wrappers, which iOS runs on the main thread.
    private nonisolated static func keep(_ urls: [URL]) {
      MainActor.assumeIsolated {
        for url in urls where url.isFileURL && url.pathExtension.lowercased() == "ferry" {
          let key = path(of: url)
          if let earlier = kept.removeValue(forKey: key), earlier.accessing {
            earlier.url.stopAccessingSecurityScopedResource()
          }
          kept[key] = (url, url.startAccessingSecurityScopedResource())
        }
      }
    }

    /// The URL iOS handed over for the file at `url`'s path, if it was kept; the caller stops
    /// accessing it (when `accessing`) once the file is read.
    static func take(_ url: URL) -> (url: URL, accessing: Bool)? {
      kept.removeValue(forKey: path(of: url))
    }

    private nonisolated static func path(of url: URL) -> String {
      url.standardizedFileURL.path(percentEncoded: false)
    }
  }
#endif
