// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import CoreImage
import XCTest

/// End-to-end flows on a simulator or device, driven through Ferry's UI (a web view, which
/// XCUITest sees through accessibility). Another Ferry (such as the `ferry` CLI on the Mac)
/// plays the other side; see CONTRIBUTING.md ("iOS UI tests").
///
/// `scripts/ios-ui-tests.sh` runs them from a clean install, with the CLI sharing test files.
/// Settings come from the environment, passed to `xcodebuild` with a `TEST_RUNNER_` prefix:
/// - `FERRY_LINK`: a share link to receive (testReceive, testOpenLink).
/// - `FERRY_TICKET`: set when `Trip.ferry` is in Ferry's folder (testOpenShareFile).
/// - `FERRY_BIG_LINK`: a share big enough to watch in the background (testBackgroundDownload).
/// - `FERRY_SHOTS`: a folder for screenshots (optional; they are always attached to the result).
/// - `FERRY_SEND_WAIT`: seconds to keep a share on for the other side to download (testSend).
/// - `FERRY_STORE_LINK`: a share to receive for the App Store screenshots (testStoreScreenshots,
///   run by `scripts/ios-store-screenshots.sh`).
@MainActor
final class FerryUITests: XCTestCase {
  private var app: XCUIApplication!
  private var shot = 0

  override func setUp() async throws {
    continueAfterFailure = false
    app = XCUIApplication()
    // Tauri sends stdout and stderr through a pipe that a thread of its own reads and logs with
    // os_log. Launched by XCTest, os_log also writes to stderr, which is that pipe: the reader
    // blocks on its own pipe, then everything that logs does, the main thread included, and
    // every UI query times out. Logging to stderr off breaks the loop.
    app.launchEnvironment["OS_ACTIVITY_DT_MODE"] = "NO"
    // `TEST_RUNNER_FERRY_RUST_LOG=debug` gives Ferry's log file more detail.
    if let level = env("FERRY_RUST_LOG") { app.launchEnvironment["RUST_LOG"] = level }
    app.launch()
    // The intro runs for about two seconds.
    XCTAssert(tab("Receive").waitForExistence(timeout: 30), "Ferry didn't start")
    waitForTabBar()
  }

  /// Open a link, check the preview, download it and open the result.
  func testReceive() throws {
    let link = try XCTUnwrap(env("FERRY_LINK"), "Set TEST_RUNNER_FERRY_LINK to a share link")
    tab("Receive").tap()
    let field = app.textFields["Paste a Ferry link"]
    XCTAssert(field.waitForExistence(timeout: 10))
    field.tap()
    field.typeText(link)
    app.buttons["Check link"].tap()

    let download = app.buttons["Download"]
    XCTAssert(download.waitForExistence(timeout: 60), "No preview for the link")
    capture("receive-preview")
    assertFitsScreen("the preview")
    download.tap()
    allowSystemPrompt()

    // Progress, every few seconds, until it is saved.
    let saved = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'On My iPhone'")).firstMatch
    let deadline = Date.now.addingTimeInterval(600)
    var n = 0
    while !saved.exists, Date.now < deadline {
      if n % 3 == 0 { capture("receive-progress") }
      n += 1
      sleep(2)
    }
    capture("receive-done")
    XCTAssert(saved.exists, "The download wasn't saved")
    assertFitsScreen("the downloads")

    let open = app.buttons.matching(NSPredicate(format: "label IN {'Open', 'Show'}")).firstMatch
    XCTAssert(open.waitForExistence(timeout: 10))
    open.tap()
    sleep(3)
    capture("receive-opened")
  }

  /// A ferry:// link opened elsewhere (here, by the system) opens Ferry at its preview.
  func testOpenLink() throws {
    let link = try XCTUnwrap(env("FERRY_LINK"), "Set TEST_RUNNER_FERRY_LINK to a share link")
    let fragment = try XCTUnwrap(link.firstIndex(of: "#"), "Not a full link: \(link)")
    let url = try XCTUnwrap(URL(string: "ferry://s" + link[fragment...]))
    XCUIDevice.shared.system.open(url)
    // iOS asks before an app opens another one.
    let open = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Open"]
    if open.waitForExistence(timeout: 5) { open.tap() }
    XCTAssert(app.wait(for: .runningForeground, timeout: 20), "The link didn't open Ferry")
    XCTAssert(app.buttons["Download"].waitForExistence(timeout: 60), "No preview for the link")
    capture("open-link")
  }

  /// A .ferry file tapped in the Files app opens Ferry at its preview: Files hands Ferry a
  /// file:// URL, which Ferry reads through iOS (as it must for a file outside its container).
  /// scripts/ios-ui-tests.sh puts `Trip.ferry` where Ferry saves files, on the simulator only;
  /// on an iPhone, save one there first and set `TEST_RUNNER_FERRY_TICKET=Trip.ferry`. (Files
  /// won't move it out of Ferry's folder under XCUITest, so a file elsewhere is checked by
  /// hand.)
  func testOpenShareFile() throws {
    try openTicketInFiles(ferryRunning: true)
  }

  /// The same when Ferry isn't running: the file launches Ferry, which still opens it (iOS hands
  /// it over with the launch, which tao ignores; see OpenedFiles.swift).
  func testOpenShareFileLaunchesFerry() throws {
    try openTicketInFiles(ferryRunning: false)
  }

  private func openTicketInFiles(ferryRunning: Bool) throws {
    guard env("FERRY_TICKET")?.isEmpty == false else {
      throw XCTSkip("No ticket file in Ferry's folder (TEST_RUNNER_FERRY_TICKET)")
    }
    if !ferryRunning { app.terminate() }
    let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
    files.launch()
    showOnMyiPhone(in: files)
    // Ferry's own place, then the Ferry folder in it, where received files go.
    for name in ["Ferry, Container", "Ferry, Folder"] {
      let folder = files.cells[name]
      XCTAssert(folder.waitForExistence(timeout: 10), "No \(name) in Files")
      folder.tap()
    }
    let ticket = files.cells.containing(NSPredicate(format: "label BEGINSWITH 'Trip'")).firstMatch
    XCTAssert(ticket.waitForExistence(timeout: 10), "Trip.ferry isn't in Ferry's folder")
    capture("files-ferry-folder")
    ticket.tap()
    let opened = app.wait(for: .runningForeground, timeout: 20)
    capture("files-tapped")
    XCTAssert(opened, "Files didn't open Ferry")
    XCTAssert(app.buttons["Download"].waitForExistence(timeout: 60), "No preview for the file")
    capture("open-file")
  }

  /// Browse › On My iPhone in the Files app.
  private func showOnMyiPhone(in files: XCUIApplication) {
    let browse = files.tabBars.buttons["Browse"]
    if browse.waitForExistence(timeout: 10) {
      browse.tap()
      // A second tap goes back to Browse's top level.
      browse.tap()
    }
    let place = files.cells.containing(.staticText, identifier: "On My iPhone").firstMatch
    XCTAssert(place.waitForExistence(timeout: 10), "No On My iPhone in Files")
    place.tap()
  }

  /// Settings › Updates says that the App Store keeps Ferry up to date.
  func testUpdatesComeFromTheAppStore() throws {
    tab("Settings").tap()
    let note = app.staticTexts["The App Store keeps Ferry up to date."]
    XCTAssert(note.waitForExistence(timeout: 10), "Settings doesn't say where updates come from")
    let failed = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'couldn' AND label CONTAINS 'update'"))
    XCTAssertEqual(failed.count, 0, "Settings couldn't load the update settings")
    capture("settings-updates")
  }

  /// The native tab bar: each tab opens its page and shows as selected; scrolling down shrinks
  /// it to icons, and the open tab tapped again goes back to the top.
  func testTabBar() throws {
    for (name, text) in [
      ("Send", "Choose files"), ("Settings", "Connections"), ("Receive", "Scan QR code"),
    ] {
      tab(name).tap()
      let page = app.webViews.descendants(matching: .any)[text].firstMatch
      XCTAssert(page.waitForExistence(timeout: 10), "\(name) didn't open")
      XCTAssert(tab(name).isSelected, "\(name) isn't shown as the open tab")
    }

    tab("Settings").tap()
    // The page's large title, not the tab's own words.
    let top = app.webViews.staticTexts["Settings"].firstMatch
    XCTAssert(top.waitForExistence(timeout: 10))
    let item = tab("Settings")
    let expanded = item.frame.height
    // Web elements exist off screen too: scrolled means the end is on screen, the title not.
    let about = app.staticTexts["Ferry by Oleksandr Rubtsov"]
    for _ in 0..<6 where !about.isHittable { app.webViews.firstMatch.swipeUp() }
    XCTAssert(settles { about.isHittable && !top.isHittable }, "Settings didn't scroll")
    // The bar shrinks with a spring; let it finish before tapping it.
    let shrank = settles { item.frame.height < expanded } && waitUntilStill(item)
    capture("tab-bar-scrolled")
    XCTAssert(shrank, "The tab bar didn't shrink on the way down (\(item.frame.height) of \(expanded))")

    item.tap()
    XCTAssert(settles { top.isHittable }, "Tapping the open tab didn't go back to the top")
    capture("tab-bar-top")
    // So does a tap on the status bar, as in any iOS app. (Not on an iPad, which shows the
    // iPhone app in a window of its own, with the status bar outside it.)
    guard !inIPadWindow else { return }
    app.webViews.firstMatch.swipeUp()
    app.webViews.firstMatch.swipeUp()
    XCTAssert(settles { !top.isHittable }, "Settings didn't scroll again")
    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(
      CGVector(dx: 0, dy: 8)
    ).tap()
    XCTAssert(settles { top.isHittable }, "Tapping the status bar didn't go back to the top")
  }

  /// Sheets close as iOS sheets do: pulled down, or with a tap on the page around them.
  func testSheets() throws {
    tab("Settings").tap()
    let relay = app.webViews.staticTexts["My own relay"].firstMatch
    scrollClear(relay)
    relay.tap()
    let howTo = app.buttons["How to"]
    XCTAssert(howTo.waitForExistence(timeout: 5), "No relay guide to open")
    scrollClear(howTo)
    let title = app.webViews.staticTexts["Run your own relay"].firstMatch

    // Pulled down from its title, the guide slides away.
    howTo.tap()
    XCTAssert(title.waitForExistence(timeout: 5), "The relay guide didn't open")
    capture("sheet-open")
    let start = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    start.press(
      forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 320)),
      withVelocity: .fast, thenHoldForDuration: 0)
    XCTAssert(settles { !title.exists }, "Pulling the sheet down didn't close it")

    // A tap above it, on the dimmed page, closes it too.
    howTo.tap()
    XCTAssert(title.waitForExistence(timeout: 5), "The relay guide didn't open again")
    sleep(1)
    // In the dimmed gap above the sheet's top edge (its title sits 24 points into it), below
    // the status bar, and to the side, clear of an iPad window's controls at its top centre.
    let above = title.frame.minY - 64
    let statusBar: CGFloat = inIPadWindow ? 12 : 64
    XCTAssertGreaterThan(above, app.windows.firstMatch.frame.minY + statusBar, "No room above the sheet")
    // Frames are in screen points; on an iPad the app's window doesn't start at the corner.
    XCUIApplication(bundleIdentifier: "com.apple.springboard").coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: app.windows.firstMatch.frame.maxX - 40, dy: above)).tap()
    XCTAssert(settles { !title.exists }, "A tap around the sheet didn't close it")

    // A short pull springs back.
    howTo.tap()
    XCTAssert(title.waitForExistence(timeout: 5), "The relay guide didn't open a third time")
    sleep(1)
    let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    from.press(
      forDuration: 0.3, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 40)),
      withVelocity: .slow, thenHoldForDuration: 0.3)
    sleep(1)
    XCTAssert(title.isHittable, "A short pull closed the sheet")
    app.buttons["Done"].firstMatch.tap()
    XCTAssert(settles { !title.exists }, "Done didn't close the sheet")
  }

  /// The page fits above the keyboard (Keyboard.swift): it ends where the keyboard starts, and
  /// the field being typed in shows. On an iPhone, and in an iPad's phone-sized window, which
  /// doesn't start at the screen's corner.
  func testKeyboard() throws {
    tab("Receive").tap()
    let field = app.textFields["Paste a Ferry link"]
    XCTAssert(field.waitForExistence(timeout: 10))
    field.tap()
    let keyboard = app.keyboards.firstMatch
    guard keyboard.waitForExistence(timeout: 5) else {
      throw XCTSkip("No keyboard on screen (the simulator uses the Mac's)")
    }
    // The keyboard and the page's new size animate.
    sleep(1)
    capture("keyboard")
    let window = app.windows.firstMatch.frame
    let page = app.webViews.firstMatch.frame
    let top = min(window.maxY, keyboard.frame.minY)
    // Frames are in screen points. The keyboard's own frame leaves out WebKit's form bar
    // above it (about 85 points with its margin), which the page also clears.
    XCTAssertLessThanOrEqual(page.maxY, top + 1, "The page goes under the keyboard: \(page) \(keyboard.frame)")
    XCTAssertGreaterThan(page.maxY, top - 130, "The page is far shorter than the room above the keyboard")
    XCTAssertGreaterThanOrEqual(page.minY, window.minY - 1, "The page moved up out of its window")
    XCTAssertLessThanOrEqual(field.frame.maxY, page.maxY, "The field is under the keyboard")
    XCTAssert(field.isHittable, "The field can't be reached")
  }

  /// Seven taps on the version turn the developer options on, as on Android; they hide again.
  func testDeveloperOptions() throws {
    tab("Settings").tap()
    let version = app.webViews.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch
    let heading = app.webViews.staticTexts["Developer"].firstMatch
    let hide = app.buttons["Hide developer options"]
    // Left on by an earlier run: the taps would do nothing, so start from off.
    if heading.exists {
      scrollClear(hide)
      hide.tap()
      XCTAssert(settles { !heading.exists }, "The developer options didn't hide")
    }
    XCTAssert(version.waitForExistence(timeout: 10), "No version to tap")
    scrollClear(version)
    for _ in 0..<7 { version.tap() }
    XCTAssert(
      app.staticTexts["Developer options are on"].waitForExistence(timeout: 5), "No word that they're on")
    XCTAssert(heading.waitForExistence(timeout: 5), "The developer options didn't appear")
    scrollClear(hide)
    sleep(1)
    capture("developer-options")
    hide.tap()
    XCTAssert(settles { !heading.exists }, "The developer options didn't hide")
  }

  /// Pick photos, share them, and keep sharing while the other side downloads.
  func testSend() throws {
    tab("Send").tap()
    try shareAPhoto()

    // The newest ticket is first.
    let copy = app.buttons["Copy link"].firstMatch
    allowSystemPrompt()
    XCTAssert(copy.waitForExistence(timeout: 120), "The share wasn't made")
    capture("send-ticket")
    assertFitsScreen("the ticket")
    copy.tap()
    // `xcrun simctl pbpaste` now has the link for the other side.
    print("FERRY_UI: link copied")

    let wait = Int(env("FERRY_SEND_WAIT") ?? "") ?? 0
    for i in 0..<(wait / 5) {
      sleep(5)
      if i % 3 == 0 { capture("send-serving") }
    }
    capture("send-end")
  }

  /// On the Send tab: Choose files → Photos & Videos → the first photos → Add.
  private func shareAPhoto() throws {
    app.buttons["Choose files"].tap()
    let photos = app.buttons["Photos & Videos"]
    XCTAssert(photos.waitForExistence(timeout: 10), "No choice between photos and files")
    capture("send-choice")
    photos.tap()

    // The photo picker runs out of process; its grid shows up as images.
    let grid = app.scrollViews.images
    XCTAssert(grid.firstMatch.waitForExistence(timeout: 20), "The photo picker didn't open")
    sleep(1)  // the picker slides in
    // Photos only: the "Private Access to Photos" note above them has an image too.
    let picks = grid.allElementsBoundByIndex.filter { $0.frame.width > 100 }.prefix(2)
    XCTAssert(!picks.isEmpty, "No photos in the picker")
    for photo in picks {
      photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
    capture("send-picked")
    let add = app.buttons.matching(NSPredicate(format: "label IN {'Add', 'Done'}")).firstMatch
    XCTAssert(add.waitForExistence(timeout: 5))
    add.tap()
  }

  /// A download that carries on after Ferry leaves the screen, with its progress in the
  /// Dynamic Island.
  func testBackgroundDownload() throws {
    let link = try XCTUnwrap(
      env("FERRY_BIG_LINK"), "Set TEST_RUNNER_FERRY_BIG_LINK to a share of a large file")
    tab("Receive").tap()
    let field = app.textFields["Paste a Ferry link"]
    XCTAssert(field.waitForExistence(timeout: 10))
    field.tap()
    field.typeText(link)
    app.buttons["Check link"].tap()
    let download = app.buttons["Download"]
    XCTAssert(download.waitForExistence(timeout: 60), "No preview for the link")
    download.tap()
    allowSystemPrompt()
    let pause = app.buttons["Pause"]
    XCTAssert(pause.waitForExistence(timeout: 60), "The download didn't start")
    sleep(3)
    capture("bg-download-app")

    XCUIDevice.shared.press(.home)
    for _ in 0..<5 {
      sleep(3)
      capture("bg-download-home")
    }
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.025)).press(forDuration: 1.2)
    sleep(2)
    capture("bg-download-expanded")

    app.activate()
    sleep(3)
    capture("bg-download-back")
  }

  /// The Live Activity: in the Dynamic Island while a share is on, expanded on a long press,
  /// and its Stop sharing button, which opens Ferry and turns the shares off.
  func testLiveActivity() throws {
    tab("Send").tap()
    let on = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Sharing'")).firstMatch
    if !on.waitForExistence(timeout: 5) {
      try shareAPhoto()
      XCTAssert(on.waitForExistence(timeout: 120), "The share wasn't made")
    }
    if (on.value as? String) != "1" { on.tap() }
    sleep(2)
    capture("activity-app")

    XCUIDevice.shared.press(.home)
    sleep(3)
    capture("activity-compact")

    // Ferry's activity in the island. Another one (iOS's own, for a background download from
    // an earlier test) may share it, so it's found by its widget rather than by position.
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let island = springboard.otherElements.matching(
      NSPredicate(format: "identifier CONTAINS 'jindo-container-view' AND identifier CONTAINS 'ferry'")
    ).firstMatch
    if island.waitForExistence(timeout: 3) {
      island.press(forDuration: 1.2)
    } else {
      // The island sits at the top centre of the screen.
      springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.025))
        .press(forDuration: 1.2)
    }
    sleep(2)
    capture("activity-expanded")

    // A link (it opens Ferry, which stops sharing), so not necessarily a button.
    let stop = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label == 'Stop sharing'")).firstMatch
    if !stop.waitForExistence(timeout: 5) {
      // Another activity took the press (iOS's own, for a background download), and Ferry's
      // isn't reachable on its own in the island. Notification Center shows it too.
      XCUIDevice.shared.press(.home)
      // Pulled down from the clock, clear of the island.
      springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.005))
        .press(
          forDuration: 0.1,
          thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.7)))
      sleep(2)
      capture("activity-notification-center")
    }
    XCTAssert(stop.waitForExistence(timeout: 5), "No Stop sharing button for Ferry's activity")
    // After a fresh install, iOS asks under the activity whether to allow Ferry's.
    let allow = springboard.buttons["Allow"]
    if allow.exists { allow.tap() }
    stop.tap()
    sleep(4)
    capture("activity-stopped")

    app.activate()
    sleep(2)
    capture("activity-back-in-ferry")
    XCTAssertEqual(on.value as? String, "0", "Stop sharing didn't turn the share off")
  }

  /// Photos → Share → Ferry: the Share Extension adds the photo, and Ferry shares it once
  /// opened.
  func testShareSheet() throws {
    tab("Send").tap()
    let before = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Sharing'")).count
    XCUIDevice.shared.press(.home)

    let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
    photos.launch()
    // Photos' "What's New" on its first start.
    let welcome = photos.buttons["Continue"]
    if welcome.waitForExistence(timeout: 3) { welcome.tap() }
    // The newest photo (the run adds one, so it was never shared before) is the last one.
    XCTAssert(photos.images.firstMatch.waitForExistence(timeout: 20), "Photos shows no photo")
    let grid = photos.scrollViews.images.count > 0 ? photos.scrollViews.images : photos.images
    let photo = grid.element(boundBy: grid.count - 1)
    sleep(1)
    photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    sleep(1)
    let share = photos.buttons["Share"]
    XCTAssert(share.waitForExistence(timeout: 10), "No Share button in Photos")
    share.tap()
    sleep(2)
    capture("sheet-open")

    let ferry = photos.cells.matching(NSPredicate(format: "label == 'Ferry'")).firstMatch
    // Not among the first apps (a phone with many apps): the apps' row, the one with
    // Messages and Mail, scrolls sideways, and ends with More.
    let appInRow = photos.cells.matching(NSPredicate(format: "label IN {'Messages', 'Mail'}"))
      .firstMatch
    if !ferry.waitForExistence(timeout: 2), appInRow.exists {
      // Swiped at the row's height: once it scrolls, Messages and Mail are gone from view.
      let screen = photos.windows.firstMatch
      let origin = screen.coordinate(withNormalizedOffset: .zero)
      let y = appInRow.frame.midY
      let width = screen.frame.width
      for _ in 0..<6 where !ferry.exists {
        origin.withOffset(CGVector(dx: width * 0.85, dy: y))
          .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: width * 0.1, dy: y)))
        _ = ferry.waitForExistence(timeout: 1)
      }
    }
    let more = photos.cells.matching(NSPredicate(format: "label == 'More'")).firstMatch
    if !ferry.exists, more.exists {
      more.tap()
    }
    capture("sheet-apps")
    XCTAssert(ferry.waitForExistence(timeout: 5), "Ferry isn't in the share sheet")
    ferry.tap()

    let ready = photos.staticTexts.matching(NSPredicate(format: "label CONTAINS 'ready in Ferry' OR label == 'Ready in Ferry'")).firstMatch
    XCTAssert(ready.waitForExistence(timeout: 30), "The extension didn't finish")
    capture("sheet-ready")
    photos.buttons["Done"].tap()
    sleep(1)

    app.activate()
    allowSystemPrompt()
    tab("Send").tap()
    let shares = app.switches.matching(NSPredicate(format: "label BEGINSWITH 'Sharing'"))
    let deadline = Date.now.addingTimeInterval(60)
    while shares.count <= before, Date.now < deadline { sleep(1) }
    capture("sheet-shared-in-ferry")
    XCTAssertGreaterThan(shares.count, before, "Ferry didn't share what was shared to it")
  }

  /// Leaving Ferry for longer than iOS allows in the background, then coming back.
  func testBackground() throws {
    XCUIDevice.shared.press(.home)
    sleep(UInt32(env("FERRY_BACKGROUND_SECONDS").flatMap(UInt32.init) ?? 45))
    app.activate()
    sleep(2)
    capture("background-return")
  }

  /// App Store screenshots: the screens of the listing, with real transfers, as `store-*.png`
  /// in `FERRY_SHOTS` (next to the numbered frames every test writes). Only run by scripts/ios-store-screenshots.sh, which sets
  /// `FERRY_STORE_LINK` (a share to receive) and starts two downloads of the phone's share once
  /// its link is in `FERRY_SHOTS/phone-link.txt`; `FERRY_SEND_WAIT` is how long to give them
  /// before the screenshots (seconds).
  func testStoreScreenshots() throws {
    guard let link = env("FERRY_STORE_LINK"), let shots = env("FERRY_SHOTS") else {
      throw XCTSkip(
        "Only for scripts/ios-store-screenshots.sh (TEST_RUNNER_FERRY_STORE_LINK and TEST_RUNNER_FERRY_SHOTS)")
    }
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    // Send: share two items, and hand their link to the script. Copied links don't reach
    // `simctl pbpaste`, so it comes from the ticket's QR code.
    // Just after launch, a tap on the native tab bar can miss it while it springs in.
    let choose = app.buttons["Choose files"]
    for _ in 0..<6 where !choose.exists {
      tab("Send").tap()
      _ = choose.waitForExistence(timeout: 5)
    }
    XCTAssert(choose.exists, "No Send page")
    sleep(1)
    try shareAPhoto()
    allowSystemPrompt()
    let qr = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Enlarge QR code'")).firstMatch
    XCTAssert(qr.waitForExistence(timeout: 300), "The share wasn't made")
    sleep(2)
    scrollClear(qr)
    qr.tap()
    sleep(2)
    storeCapture("send-qr")
    let phoneLink = try XCTUnwrap(qrMessage(in: XCUIScreen.main.screenshot()), "No QR code to read")
    try phoneLink.write(to: URL(filePath: shots).appending(path: "phone-link.txt"), atomically: true, encoding: .utf8)
    app.buttons["Close"].tap()
    sleep(1)

    // The ticket, with the script's two receivers downloading.
    sleep(env("FERRY_SEND_WAIT").flatMap(UInt32.init) ?? 10)
    // The heading carries the count of shares ("Shared now 1").
    let sharedNow = app.webViews.firstMatch.descendants(matching: .any)
      .matching(NSPredicate(format: "label BEGINSWITH 'Shared now'")).firstMatch
    XCTAssert(sharedNow.waitForExistence(timeout: 10), "No list of shares")
    scrollUntil(sharedNow, isAbove: 150)
    for letter in ["a", "b", "c", "d"] {
      storeCapture("send-ticket-\(letter)")
      sleep(2)
    }

    // The Live Activity, expanded in the Dynamic Island, over the first home screen.
    XCUIDevice.shared.press(.home)
    sleep(2)
    XCUIDevice.shared.press(.home)
    sleep(4)  // the home screen's widgets load
    let island = springboard.otherElements.matching(
      NSPredicate(format: "identifier CONTAINS 'jindo-container-view' AND identifier CONTAINS 'ferry'")
    ).firstMatch
    let stop = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label == 'Stop sharing'")).firstMatch
    for _ in 0..<3 where !stop.exists {
      if island.waitForExistence(timeout: 3) {
        island.press(forDuration: 1.2)
      } else {
        springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.025)).press(forDuration: 1.2)
      }
      _ = stop.waitForExistence(timeout: 3)
    }
    XCTAssert(stop.exists, "The Live Activity didn't expand")
    sleep(1)
    storeCapture("live-activity")
    app.activate()
    sleep(2)

    // Settings, at Connections: the privacy settings.
    tab("Settings").tap()
    let connections = app.staticTexts["Connections"].firstMatch
    XCTAssert(connections.waitForExistence(timeout: 10))
    scrollUntil(connections, isAbove: 260)
    sleep(1)
    storeCapture("settings-privacy")

    // Receive: the preview of a share, then its download, paused afterwards so that its
    // "complete" banner can't cover the screenshots after it.
    tab("Receive").tap()
    let field = app.textFields["Paste a Ferry link"]
    XCTAssert(field.waitForExistence(timeout: 10))
    field.tap()
    field.typeText(link)
    app.buttons["Check link"].tap()
    let download = app.buttons["Download"]
    XCTAssert(download.waitForExistence(timeout: 60), "No preview for the link")
    dismissKeyboard()
    sleep(1)
    storeCapture("receive-preview")
    download.tap()
    allowSystemPrompt()
    let pause = app.buttons["Pause"]
    XCTAssert(pause.waitForExistence(timeout: 60), "The download didn't start")
    for letter in ["a", "b", "c"] {
      sleep(3)
      storeCapture("receive-downloads-\(letter)")
    }
    if pause.exists { pause.tap() }
    sleep(1)

    // Photos → Share → Ferry.
    XCUIDevice.shared.press(.home)
    let photos = XCUIApplication(bundleIdentifier: "com.apple.mobileslideshow")
    photos.launch()
    let welcome = photos.buttons["Continue"]
    if welcome.waitForExistence(timeout: 3) { welcome.tap() }
    XCTAssert(photos.images.firstMatch.waitForExistence(timeout: 20), "Photos shows no photo")
    // The newest photo, the script's picture, is the last one. Photos may still be settling
    // (or greeting) on its first start, so the tap is tried again.
    let share = photos.buttons["Share"]
    for _ in 0..<4 where !share.exists {
      for name in ["Continue", "Not Now", "OK"] where photos.buttons[name].exists {
        photos.buttons[name].tap()
      }
      sleep(2)
      let grid = photos.scrollViews.images.count > 0 ? photos.scrollViews.images : photos.images
      grid.element(boundBy: grid.count - 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
      _ = share.waitForExistence(timeout: 5)
    }
    XCTAssert(share.exists, "No Share button in Photos")
    share.tap()
    sleep(2)
    let ferry = photos.cells.matching(NSPredicate(format: "label == 'Ferry'")).firstMatch
    XCTAssert(ferry.waitForExistence(timeout: 5), "Ferry isn't in the first apps of the share sheet")
    storeCapture("share-sheet-apps")
    ferry.tap()
    let ready = photos.staticTexts.matching(
      NSPredicate(format: "label CONTAINS 'ready in Ferry' OR label == 'Ready in Ferry'")
    ).firstMatch
    XCTAssert(ready.waitForExistence(timeout: 30), "The extension didn't finish")
    sleep(7)  // Ferry's "Ready to share" banner goes away
    storeCapture("share-sheet-ready")
    photos.buttons["Done"].tap()
  }

  /// A walkthrough for App Review, paced for watching while the Mac records the phone's screen:
  /// receive a share, see it in Files, then share a folder from the phone. Only runs with
  /// `FERRY_DEMO_LINK` (the share to receive) and `FERRY_DEMO_FOLDER` (the name of the folder
  /// that share saves, which is then shared back).
  func testReviewDemo() throws {
    guard let link = env("FERRY_DEMO_LINK"), let folder = env("FERRY_DEMO_FOLDER") else {
      throw XCTSkip("Only for recording the App Review demo (TEST_RUNNER_FERRY_DEMO_LINK and _FOLDER)")
    }
    // After a fresh install, iOS asks about the local network first.
    allowSystemPrompt()
    // Receive: paste the link, look at the preview, download.
    let field = app.textFields["Paste a Ferry link"]
    for _ in 0..<6 where !field.exists {
      tab("Receive").tap()
      _ = field.waitForExistence(timeout: 5)
    }
    XCTAssert(field.exists, "No Receive page")
    sleep(3)
    field.tap()
    sleep(1)
    field.typeText(link)
    sleep(1)
    app.buttons["Check link"].tap()
    let download = app.buttons["Download"]
    XCTAssert(download.waitForExistence(timeout: 90), "No preview for the link")
    dismissKeyboard()
    sleep(5)
    download.tap()
    allowSystemPrompt()
    let saved = app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'On My iPhone'")).firstMatch
    XCTAssert(saved.waitForExistence(timeout: 300), "The download wasn't saved")
    sleep(4)

    // The files in the Files app.
    let open = app.buttons.matching(NSPredicate(format: "label IN {'Open', 'Show'}")).firstMatch
    if open.waitForExistence(timeout: 10) {
      open.tap()
      sleep(6)
      app.activate()
      sleep(2)
    }

    // Send: share the received folder from the phone.
    let choose = app.buttons["Choose a folder"]
    for _ in 0..<6 where !choose.exists {
      tab("Send").tap()
      _ = choose.waitForExistence(timeout: 5)
    }
    XCTAssert(choose.exists, "No Send page")
    sleep(2)
    choose.tap()
    try pickFolder(folder)
    allowSystemPrompt()
    let qr = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Enlarge QR code'")).firstMatch
    XCTAssert(qr.waitForExistence(timeout: 120), "The share wasn't made")
    sleep(4)
    scrollClear(qr)
    qr.tap()
    sleep(5)
    app.buttons["Close"].tap()
    sleep(3)
  }

  /// In the folder picker: into Ferry's folder (On My iPhone › Ferry › Ferry), then `name`,
  /// then Open. The picker opens wherever it was last, so it climbs back out if it has to.
  private func pickFolder(_ name: String) throws {
    let target = app.cells["\(name), Folder"]
    let steps = [
      app.cells["Ferry, Folder"], app.cells["Ferry, Container"],
      app.cells.containing(.staticText, identifier: "On My iPhone").firstMatch,
    ]
    let back = app.buttons["BackButton"]
    let browse = app.tabBars.buttons["Browse"]
    for _ in 0..<8 {
      sleep(1)  // the picker slides in, or into a folder
      if target.exists { break }
      if let step = steps.first(where: { $0.exists && $0.isHittable }) {
        step.tap()
      } else if browse.exists, !browse.isSelected {
        browse.tap()
      } else if back.exists {
        back.tap()
      } else {
        print(app.debugDescription)
        break
      }
    }
    XCTAssert(target.waitForExistence(timeout: 3), "No \(name) folder in the picker")
    sleep(2)
    target.tap()
    sleep(2)
    let open = app.buttons["Open"]
    XCTAssert(open.waitForExistence(timeout: 8), "No Open button in the picker")
    open.tap()
  }

  // ------------------------------------------------------------------- helpers

  /// The text of the QR code in a screenshot.
  private func qrMessage(in screenshot: XCUIScreenshot) -> String? {
    guard let image = CIImage(image: screenshot.image),
      let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil)
    else { return nil }
    return detector.features(in: image).compactMap { ($0 as? CIQRCodeFeature)?.messageString }.first
  }

  /// Scroll the page with held drags until `element`'s top is at most `y` points down.
  private func scrollUntil(_ element: XCUIElement, isAbove y: CGFloat) {
    let from = app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
    for _ in 0..<12 {
      let top = element.frame.minY
      if top <= y, top >= 60 { return }
      let up = top > y
      let step = min(200, max(40, abs(top - y)))
      from.press(
        forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: up ? -step : step)),
        withVelocity: .slow, thenHoldForDuration: 0.4)
    }
  }

  /// Hide the keyboard by tapping the page well above it, clear of anything to press.
  private func dismissKeyboard() {
    guard app.keyboards.firstMatch.exists else { return }
    let toolbarDone = app.buttons["Done"]
    if toolbarDone.exists, toolbarDone.isHittable {
      toolbarDone.tap()
    } else {
      app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.12)).tap()
    }
    _ = settles { !app.keyboards.firstMatch.exists }
  }

  /// A screenshot for the App Store, `store-<name>.png` in `FERRY_SHOTS`.
  private func storeCapture(_ name: String) {
    let screenshot = XCUIScreen.main.screenshot()
    let attachment = XCTAttachment(screenshot: screenshot)
    attachment.name = "store-\(name)"
    attachment.lifetime = .keepAlways
    add(attachment)
    if let dir = env("FERRY_SHOTS") {
      try? screenshot.pngRepresentation.write(to: URL(filePath: dir).appending(path: "store-\(name).png"))
    }
  }

  /// Answer the system's question about notifications, which Ferry asks once something
  /// transfers, so it doesn't cover the app.
  private func allowSystemPrompt() {
    let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
    if allow.waitForExistence(timeout: 4) { allow.tap() }
  }

  /// The tab bar springs in after the intro (Chrome.swift), and its tabs exist as soon as it
  /// starts to. A tap in the first half second is aimed at where the bar was a moment ago and
  /// never reaches it: the tab isn't selected and its page doesn't open. The frames XCUITest
  /// reports follow the spring (28 pt up over about 0.65 s), so wait until they stop changing.
  private func waitForTabBar() {
    XCTAssert(waitUntilStill(tab("Receive"), within: 10), "The tab bar didn't settle")
  }

  /// Wait until an element is hittable and its frame is the same in two looks 0.2 s apart,
  /// then a little longer as a margin. False if it's gone or still moving at the deadline.
  private func waitUntilStill(_ element: XCUIElement, within timeout: TimeInterval = 5) -> Bool {
    var last = CGRect.null
    let still = settles(within: timeout) {
      // Its frame fails the test outright if it has gone (a dialog hides the tab bar).
      guard element.exists else { return false }
      let frame = element.frame
      defer { last = frame }
      return element.isHittable && frame == last
    }
    if still { usleep(300_000) }
    return still
  }

  /// A tab, whose label may carry a count ("Send 1").
  private func tab(_ name: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, "\(name) ")).firstMatch
  }

  /// Whether `condition` holds within `timeout` seconds, for things that animate into place.
  private func settles(within timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
    let deadline = Date.now.addingTimeInterval(timeout)
    while !condition() {
      if Date.now > deadline { return false }
      usleep(200_000)
    }
    return true
  }

  private func env(_ name: String) -> String? {
    ProcessInfo.processInfo.environment[name].flatMap { $0.isEmpty ? nil : $0 }
  }

  /// Nothing may scroll sideways: every element of the page fits the screen's width.
  private func assertFitsScreen(_ what: String, file: StaticString = #filePath, line: UInt = #line) {
    let width = app.windows.firstMatch.frame.width
    let wide = app.webViews.firstMatch.descendants(matching: .any).allElementsBoundByIndex.filter {
      $0.exists && $0.frame.width > 0 && $0.frame.maxX > width + 1
    }
    XCTAssert(
      wide.isEmpty,
      "\(what) is wider than the screen: \(wide.prefix(5).map { "\($0.label) \($0.frame)" })",
      file: file, line: line)
  }

  /// On an iPad, which shows this iPhone app in a phone-sized window of its own.
  private var inIPadWindow: Bool {
    let screen = XCUIApplication(bundleIdentifier: "com.apple.springboard").frame
    return app.windows.firstMatch.frame.width < screen.width - 1
  }

  /// Scroll the page until `element` is on screen and clear of the floating tab bar, which
  /// would take a tap meant for it. Held drags, which move the page without a fling.
  private func scrollClear(_ element: XCUIElement) {
    let barTop = tab("Settings").frame.minY - 24
    for _ in 0..<10 {
      let frame = element.frame
      if element.isHittable, frame.maxY < barTop, frame.minY > 120 { return }
      let up = frame.maxY >= barTop || !element.isHittable && frame.minY > 0
      let from = app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      from.press(
        forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: up ? -180 : 180)),
        withVelocity: .default, thenHoldForDuration: 0.3)
    }
  }

  private func capture(_ name: String) {
    shot += 1
    let label = String(format: "%02d-%@", shot, name)
    let screenshot = XCUIScreen.main.screenshot()
    let attachment = XCTAttachment(screenshot: screenshot)
    attachment.name = label
    attachment.lifetime = .keepAlways
    add(attachment)
    if let dir = env("FERRY_SHOTS") {
      try? screenshot.pngRepresentation.write(to: URL(filePath: dir).appending(path: "\(label).png"))
    }
  }
}
