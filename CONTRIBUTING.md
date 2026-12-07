# Contributing to Ferry

Use the issue forms for bugs and feature requests. Use sample files when reporting a transfer
problem and redact tickets, device IDs, IP addresses, and personal paths from public reports.
For vulnerabilities, follow the [security policy](SECURITY.md). Everyone taking part in the project
follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## Develop locally

Start with the [build prerequisites](README.md#build-from-source). On Ubuntu 22.04,
install the same native packages used by CI.

```sh
sudo apt-get update
sudo apt-get install -y build-essential libssl-dev libwebkit2gtk-4.1-dev \
  libayatana-appindicator3-dev librsvg2-dev libdbus-1-dev pkg-config patchelf libxdo-dev libfuse2 file xdg-utils
```

Run these commands from the repository root. On Windows, use `npm.cmd` if PowerShell's
execution policy blocks the npm wrapper.

```sh
npm --prefix app ci
npm --prefix app run tauri dev
```

Use `npm --prefix app run dev` to work on the interface in a browser with sample data.
Run `./build.sh --check` on macOS or Linux or `./build.ps1 -Check` on Windows before opening a PR.
The check builds the web assets for the desktop crate, runs the frontend and Rust tests,
and checks formatting and lint. The core and CLI also have a Rust 1.91 CI job.

| Area | Location |
| --- | --- |
| Transfer engine and integration tests | `crates/ferry-core/` |
| CLI | `crates/ferry-cli/` |
| Desktop commands, tray, and link handling | `app/src-tauri/` |
| Svelte interface and tests | `app/src/` |

When changing a Rust type used by the UI, regenerate `app/src/lib/contract.generated.ts`
with `UPDATE_CONTRACT=1 cargo test --locked -p ferry-core --test contract`. In PowerShell,
set `$env:UPDATE_CONTRACT = '1'` before running that test and clear it afterward. Update
`app/src/lib/types.ts` as needed and run the frontend type check.

When changing the app or ticket icon, update its source under `app/src-tauri/icons/` and run
`pwsh -File scripts/make-icons.ps1` on Windows. It also writes the iOS icons and the Android
adaptive icon, and copies the Android set into `app/src-tauri/gen/android`. When changing the mascot artwork, update its
source under `branding/art/` and run `python3 scripts/make-art.py` (needs Pillow with WebP
support). It writes the in-app images and the installer images. After dependency updates, regenerate
`THIRD_PARTY_NOTICES.md` with `node scripts/third-party-notices.mjs` after installing the app dependencies.
It lists the Android libraries through Gradle, so set `JAVA_HOME` to the JDK the Android build
uses (see below); without one it keeps the Android list already in the file. CI runs it with
`--check` and fails when the file is out of date: the Checks jobs (and `./build.sh --check`) check
the Rust and npm lists with `--check --skip-android`, and the Android job checks all three.
Dependabot's pull requests get the file regenerated and committed for them (see
[Releasing](docs/RELEASING.md#third-party-notices)).

## Android

The Android app is the same Tauri app (`app/src-tauri`) with its Android Studio project in
`app/src-tauri/gen/android`. Phones send and receive. You need Android Studio's SDK with
an NDK, JDK 21 (this Gradle version doesn't run on newer JDKs), and the Rust Android targets,
which `npm --prefix app run tauri android init` installs. Set `JAVA_HOME` to the JDK 21 and
`NDK_HOME` to the NDK folder, then:

```sh
npm --prefix app run tauri android dev                                   # on a connected phone
npm --prefix app run tauri android build -- --debug --apk --target aarch64
```

Ferry ships two Android builds from one project, chosen with the Gradle property `ferryDist`
(set `ORG_GRADLE_PROJECT_ferryDist=play` or `direct`):

| | `play` (default) | `direct` |
| --- | --- | --- |
| Package | `com.xenvaultinteractive.ferry` | `com.xenvaultinteractive.ferry.direct` |
| Ships through | Google Play | GitHub releases and ferry.xenvaultinteractive.com |
| Updates | Play in-app updates | `latest.json` on downloads.xenvaultinteractive.com |
| Channel code | `gen/android/app/src/play` | `gen/android/app/src/direct` |

The Rust side reads the channel as `env!("FERRY_DISTRIBUTION")`. Phone Rust, shared with iOS,
lives in `app/src-tauri/src/mobile_receive.rs` (saving to Downloads/Ferry, the transfer
notification) and `mobile_send.rs` (copying picked or shared files into Ferry and sharing them,
the notification's Stop button); Android-only Rust is `android_updates.rs`. Their Kotlin halves
are the `ferry-mobile` plugin in
`app/src-tauri/plugins/ferry-mobile` and `UpdatePlugin` in each channel folder. The plugin
reports Android's side (Share menu, Stop button, copy progress) through a channel Rust passes
to its `watch` command at startup.
Release signing reads `gen/android/keystore.properties` (gitignored) or environment variables;
see [Releasing](docs/RELEASING.md#android). CI builds both channels as debug APKs and checks
them with `scripts/android-release.mjs`, whose tests run with `node --test "scripts/*.test.mjs"`.

To preview the phone layout in a browser, run `npm --prefix app run dev` and open
`http://localhost:1420/?mobile` (Android) or `http://localhost:1420/?platform=ios` (iPhone) with
the browser's device toolbar. The iPhone's tab bar is native, so the preview draws a stand-in;
check the real one on a simulator.

## iOS

The iPhone app is the same Tauri app, with its Xcode project in `app/src-tauri/gen/apple`
(generated from `project.yml` by XcodeGen). It needs iOS 26 or later and runs on iPhone only.
You need a Mac with Xcode 26 selected (`sudo xcode-select -s /Applications/Xcode.app`; Tauri
ignores `DEVELOPER_DIR`), XcodeGen and CocoaPods (`brew install xcodegen cocoapods`), and
`rustup target add aarch64-apple-ios aarch64-apple-ios-sim`. Then:

```sh
npm --prefix app run tauri ios build -- --target aarch64-sim --debug   # simulator
npm --prefix app run tauri ios build -- --target aarch64 --debug       # a connected iPhone
xcrun devicectl device install app --device <device> app/src-tauri/gen/apple/build/arm64/Ferry.ipa
```

Development builds sign automatically with the team in `tauri.conf.json`
(`bundle > iOS > developmentTeam`). The iPhone app's bundle ID is
`com.xenvaultinteractive.ferry.app` (`tauri.ios.conf.json`), its extensions' end in
`.LiveActivity` and `.ShareExtension`.

What lives where:

- **Rust.** The phone code is shared with Android: `mobile_receive.rs` (saving received files,
  the transfer status), `mobile_send.rs` (copying picked or shared files into Ferry, sharing
  them) and `phone.rs` (pure helpers, tested on every platform). iOS-only Rust is behind
  `cfg(target_os = "ios")`: the engine keeps its own copy of shared files
  (`Config::keep_shared_data`), and paths saved under an earlier app container are moved to
  the current one at startup, because iOS moves an app's files when it is updated.
- **Swift.** `plugins/ferry-mobile/ios` is the iOS half of the `ferry-mobile` plugin (the
  Kotlin half is `android/`). `FerryMobileCore` holds file handling and the types the
  extensions share, without UI, and has Swift Testing tests; `FerryMobile` is the plugin
  (pickers, Files, Quick Look, share sheets, background time, the Live Activity, background
  downloads).
- **The look.** The pages are the shared Svelte UI with an iOS skin (`app/src/ios.css`, under
  `<html class="ios">`; components branch on `isIos()` where the markup differs). The tab bar
  is native SwiftUI Liquid Glass over the web view (`FerryMobile/Chrome.swift`): the page
  sends what it shows with the `set_chrome` command, and taps come back as `ferry-tab` events.
  In-page icons are Lucide, copied in by `node --experimental-strip-types
  app/scripts/gen-ios-icons.ts`. Dialogs are sheets that close by swiping, tapping around
  them, or Escape, all through `close()` (`lib/ios/sheet.ts`). Text follows the phone's text
  size through `--ios-type` (`lib/ios/type.ts`); write iOS font sizes with the `--t-*` tokens,
  not pixels. Controls are 44-point targets, as Apple's guidelines ask. The iPhone app is
  portrait only (`Phone.repairSafeArea` is ready for when landscape returns), and an iPhone
  app only (`TARGETED_DEVICE_FAMILY` 1): an iPad shows it in a phone-sized window.
- **Extensions** in `gen/apple`: `FerryLiveActivity` (Lock Screen and Dynamic Island) and
  `FerryShare` ("Ferry" in other apps' share sheets). They share an App Group with the app.
- **Info.plist.** iOS keys go in `app/src-tauri/Info.ios.plist`, which Tauri merges into
  `gen/apple/ferry-desktop_iOS/Info.plist` on every `tauri ios build`. XcodeGen rewrites that
  file without them, so after changing `project.yml` run `xcodegen generate` first and the
  Tauri build after it.
- **The Xcode project** and its `Info.plist` files are committed as `xcodegen generate` writes
  them, which CI checks for the project. Tauri's builds edit them (the signing team, the
  version and build number, the merged keys), so run `xcodegen generate` again before
  committing `gen/apple`. The version the extensions report is in `gen/apple/Version.xcconfig`, which
  Release Please keeps in step with the app's.

Tests:

```sh
# The Swift package (iOS simulator only: Tauri's Swift API needs UIKit)
cd app/src-tauri/plugins/ferry-mobile/ios
xcodebuild test -scheme tauri-plugin-ferry-mobile-Package -destination 'platform=iOS Simulator,name=iPhone 17'

# End-to-end UI tests (FerryUITests), after a `tauri ios build` for the same destination
cd app/src-tauri/gen/apple
TEST_RUNNER_FERRY_LINK=<a share link> xcodebuild test -project ferry-desktop.xcodeproj \
  -scheme ferry-desktop_iOS -destination 'platform=iOS Simulator,name=iPhone 17' FERRY_SKIP_RUST_BUILD=1
```

The UI tests drive Ferry through Receive, Send (Photos), the share sheet, the Live Activity and
the background; the `ferry` CLI on the Mac plays the other device (`ferry share <file>` prints a
link). `scripts/ios-ui-tests.sh` does all of it: it shares test files with the CLI, builds and
installs Ferry cleanly on a simulator (or on a connected iPhone with `FERRY_UI_DEVICE=<udid>`)
and runs every test, keeping the screenshots. See the comment at the top of `FerryUITests.swift` for their settings. They launch Ferry
with `OS_ACTIVITY_DT_MODE=NO`: under XCTest, os_log also writes to stderr, which Tauri reads
through a pipe of its own, and that loop blocks the app.

The simulator can't run background tasks: background downloads, and iOS pausing Ferry about
30 seconds after it leaves the screen, need a real iPhone.

## macOS smoke test

1. From a clean clone, run `./build.sh --check` and `./build.sh --bundle`. Open the DMG in
   `target/release/bundle/dmg/` and copy Ferry to Applications, or open the installer package in
   `target/release/bundle/pkg/`, which installs Ferry into Applications.
2. Launch Ferry. Confirm the menu bar item works, closing the window leaves the app running,
   and **Quit Ferry** exits.
3. With Ferry closed and then again with it running, open a sample `.ferry` file or a
   share link from a second device (the web page hands off to `ferry://`). Confirm the Receive view opens with the correct share.
4. Transfer a sample file and folder in both directions with the second device. Compare the
   files, try pausing and resuming a download, and confirm **Stop sharing** blocks a fresh request.
5. Repeat a transfer with the devices on different networks to exercise internet discovery.
   Record the macOS version, chip, and whether Ferry reported **Direct** or **Via relay**.

## License and CLA

Ferry is licensed under the [GPL-3.0-only](LICENSE) with the additional terms in
[NOTICE.md](NOTICE.md). Read the [Contributor License Agreement](CLA.md) and tick "I agree to
version 1.0 of the Ferry Contributor License Agreement" in the description of each pull request.
The CLA check fails until it is ticked. You keep the copyright in your work; the agreement lets
the author ship Ferry, including the app store builds, and choose its license in the future.
Pull requests are squash-merged with their description as the commit message, so the ticked box
stays in the history as the record of your agreement; keep it in the description.

Start each new source file with the license header that `node scripts/license-headers.mjs`
checks (run it with `--fix` to add it).

## Pull requests

Use a Conventional Commit title such as `feat: add share expiry` or
`fix: restore the download queue`. GitHub uses the PR title as the squash commit subject.
Release Please uses that subject in the changelog, so describe the change in terms users will
recognize. Include what you tested and the platforms involved. [Conventional Commits](https://www.conventionalcommits.org/)

Maintainers can follow the [release guide](docs/RELEASING.md).
