// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! Ferry's phone integration, called from the app's Rust code (never from the webview):
//! saving received files into the shared Downloads collection, opening and sharing them,
//! picking files to send and copying them into Ferry's storage, receiving files from other
//! apps' Share menus, and a foreground service that keeps transfers and shares alive with the
//! screen off (on iOS: a Live Activity and the background time iOS allows). The phone reports
//! back through the channel given to [`FerryMobile::watch`].
//!
//! The Android half is Kotlin (`android/`), the iOS half Swift (`ios/`); both implement the
//! same commands with the same arguments and results.

#![cfg(mobile)]

use serde::{
    Deserialize, Serialize,
    de::{DeserializeOwned, IgnoredAny as Ignored},
};
use tauri::{
    Manager, Runtime,
    ipc::{Channel, InvokeResponseBody},
    plugin::{Builder, PluginHandle, TauriPlugin},
};

#[cfg(target_os = "android")]
const PLUGIN_IDENTIFIER: &str = "com.xenvaultinteractive.ferry.mobile";

#[cfg(target_os = "ios")]
tauri::ios_plugin_binding!(init_plugin_ferry_mobile);

/// A file saved where the phone keeps received files.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SavedFile {
    /// The saved file: a `content://` URI on Android, a `file://` URL on iOS.
    pub uri: String,
    /// The name it was saved under (` (1)` is added when the name is taken).
    pub name: String,
}

/// What the transfer notification shows. `progress` is a percentage; `None` is an
/// indeterminate bar, or no bar while `sharing`. With `sharing`, the notification also has a
/// "Stop sharing" button, which arrives as [`MobileEvent::StopSharing`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TransferStatus {
    pub title: String,
    pub text: String,
    pub progress: Option<u8>,
    pub sharing: bool,
    /// Something is downloading: iOS may keep Ferry running in the background for it.
    pub downloading: bool,
}

/// What the phone tells Ferry, through the channel given to [`FerryMobile::watch`].
// Not `Eq`: the back gesture's progress is a float.
#[derive(Debug, Clone, PartialEq, Deserialize)]
#[serde(
    tag = "type",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum MobileEvent {
    /// Files shared to Ferry from another app's Share menu.
    Shared { uris: Vec<String> },
    /// Something was shared to Ferry, but no files (for example, only text).
    SharedNothing,
    /// The notification's "Stop sharing" button (Android; on iOS the Live Activity's opens
    /// Ferry with a link instead).
    StopSharing,
    /// The phone stopped letting Ferry run in the background: Android's daily limit for the
    /// foreground service, or the end of the background time iOS gives an app.
    Timeout,
    /// iOS is about to suspend Ferry in the background with shares on: they can't be reached
    /// until Ferry is opened again. Shares stay on, so their links work again then. (A download
    /// only waits, and carries on then, so it sends nothing.)
    BackgroundEnded,
    /// Progress of [`FerryMobile::stage`].
    StageProgress { done_bytes: u64, total_bytes: u64 },
    /// Android: the back gesture or button, while [`FerryMobile::set_back_enabled`] has Ferry
    /// take it. `progress` (0–1) and `edge` (1 from the left, -1 from the right) follow the
    /// gesture for the predictive-back preview; `phase` "invoked" is Back itself.
    Back {
        phase: BackPhase,
        progress: f32,
        edge: i8,
    },
    /// iOS: a tab of the native tab bar (see [`FerryMobile::set_chrome`]) was tapped. `view`
    /// is the page's name for it: "send", "receive" or "settings".
    Tab { view: String },
    /// Android: the on-screen keyboard came up over the bottom of Ferry's window (`shown`), or
    /// went away. Sent on each change.
    Keyboard { shown: bool },
}

/// Where a back gesture is (see [`MobileEvent::Back`]).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum BackPhase {
    Started,
    Progress,
    Cancelled,
    Invoked,
}

/// What a haptic marks (see [`FerryMobile::haptic`]).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Haptic {
    /// A small step: a toggle, a tab.
    Tick,
    /// Something done: a share made, a download finished, a link copied.
    Confirm,
    /// Something refused: an error.
    Reject,
}

/// What iOS's native tab bar shows (see [`FerryMobile::set_chrome`]).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Chrome {
    /// The tab that is open: "send", "receive" or "settings".
    pub view: String,
    /// Counts shown on tabs, with their words for VoiceOver.
    pub badges: Vec<Badge>,
    /// The bar is shown. The page hides it under its dialogs, the QR scanner and the intro.
    pub visible: bool,
    /// The page was scrolled down: the bar shrinks to its icons, as iOS tab bars do.
    pub minimized: bool,
}

/// A count on a tab of the native tab bar.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Badge {
    pub view: String,
    /// What the badge shows, such as "3" or "99+".
    pub count: String,
    /// What VoiceOver reads, such as "3 downloads under way".
    pub text: String,
}

/// The result of copying picked items into Ferry's storage.
#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Staged {
    /// One path per item that had files: a file, or a folder.
    pub paths: Vec<String>,
    /// Picked folders that had no files.
    pub skipped: usize,
}

#[derive(Deserialize)]
struct Picked {
    uris: Vec<String>,
}

#[cfg(target_os = "ios")]
#[derive(Deserialize)]
struct OpenedFile {
    bytes: Vec<u8>,
}

#[derive(Serialize)]
struct WatchArgs {
    channel: Channel<serde_json::Value>,
}

#[derive(Serialize)]
struct StageArgs<'a> {
    uris: &'a [String],
    dest: &'a str,
}

#[derive(Serialize)]
struct TextArgs<'a> {
    text: &'a str,
    title: Option<&'a str>,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SaveArgs<'a> {
    path: &'a str,
    relative_dir: &'a str,
}

#[derive(Serialize)]
struct UriArgs<'a> {
    uri: &'a str,
}

#[derive(Serialize)]
struct UrisArgs<'a> {
    uris: &'a [String],
}

#[derive(Serialize)]
struct HapticArgs {
    kind: Haptic,
}

#[cfg(target_os = "android")]
#[derive(Serialize)]
struct BackArgs {
    enabled: bool,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct TransferArgs<'a> {
    active: bool,
    #[serde(flatten)]
    status: Option<&'a TransferStatus>,
}

/// Handle to the phone side. Calls block until the phone answers, so make them from a
/// blocking thread.
pub struct FerryMobile<R: Runtime>(PluginHandle<R>);

impl<R: Runtime> FerryMobile<R> {
    fn call<T: DeserializeOwned>(&self, command: &str, args: impl Serialize) -> Result<T, String> {
        self.0
            .run_mobile_plugin(command, args)
            .map_err(|e| e.to_string())
    }

    /// Copy `path` into `relative_dir` (see `phone::DOWNLOADS_DIR`): of shared storage on
    /// Android, of the app's Documents folder (shown in Files) on iOS.
    pub fn save_to_downloads(&self, path: &str, relative_dir: &str) -> Result<SavedFile, String> {
        self.call("saveToDownloads", SaveArgs { path, relative_dir })
    }

    /// Open a saved file in whatever app handles its type.
    pub fn open(&self, uri: &str) -> Result<(), String> {
        self.call::<Ignored>("open", UriArgs { uri }).map(drop)
    }

    /// Offer saved files to other apps through the share sheet.
    pub fn share(&self, uris: &[String]) -> Result<(), String> {
        self.call::<Ignored>("share", UrisArgs { uris }).map(drop)
    }

    /// Open the system's Downloads view.
    pub fn show_downloads(&self) -> Result<(), String> {
        self.call::<Ignored>("showDownloads", ()).map(drop)
    }

    /// Receive the phone's events. Files shared to Ferry before this call arrive right away.
    pub fn watch(
        &self,
        on_event: impl Fn(MobileEvent) + Send + Sync + 'static,
    ) -> Result<(), String> {
        let channel = Channel::new(move |body| {
            let parsed = match body {
                InvokeResponseBody::Json(json) => serde_json::from_str::<MobileEvent>(&json),
                InvokeResponseBody::Raw(bytes) => serde_json::from_slice::<MobileEvent>(&bytes),
            };
            match parsed {
                Ok(event) => on_event(event),
                Err(e) => tracing::warn!("unexpected event from the phone: {e}"),
            }
            Ok(())
        });
        self.call::<Ignored>("watch", WatchArgs { channel })
            .map(drop)
    }

    /// Let the user pick files. Empty when they cancel.
    pub fn pick_files(&self) -> Result<Vec<String>, String> {
        self.call::<Picked>("pickFiles", ()).map(|p| p.uris)
    }

    /// Let the user pick a folder (a `content://` tree URI on Android). `None` when they cancel.
    pub fn pick_folder(&self) -> Result<Option<String>, String> {
        self.call::<Picked>("pickFolder", ())
            .map(|p| p.uris.into_iter().next())
    }

    /// Copy picked or shared items (files, or folder trees) into `dest`, an existing empty
    /// folder. Progress arrives as [`MobileEvent::StageProgress`]. Fails before copying when
    /// the phone hasn't enough room.
    pub fn stage(&self, uris: &[String], dest: &str) -> Result<Staged, String> {
        self.call("stage", StageArgs { uris, dest })
    }

    /// Read a ticket file opened in Ferry from Files or another app, given by its `file://`
    /// URL. iPhone only: Android hands over `content://` URIs, which Rust reads itself.
    #[cfg(target_os = "ios")]
    pub fn read_opened_file(&self, uri: &str) -> Result<Vec<u8>, String> {
        self.call::<OpenedFile>("readOpenedFile", UriArgs { uri })
            .map(|f| f.bytes)
    }

    /// Offer a text, such as a share link, through the share sheet.
    pub fn share_text(&self, text: &str, title: Option<&str>) -> Result<(), String> {
        self.call::<Ignored>("shareText", TextArgs { text, title })
            .map(drop)
    }

    /// Play the system's touch feedback for `kind`. Android follows the phone's own
    /// touch-feedback setting, iOS its System Haptics setting.
    pub fn haptic(&self, kind: Haptic) -> Result<(), String> {
        self.call::<Ignored>("haptic", HapticArgs { kind })
            .map(drop)
    }

    /// Whether Back goes to Ferry's page (as [`MobileEvent::Back`]) or to the activity, which
    /// sends Ferry to the background.
    #[cfg(target_os = "android")]
    pub fn set_back_enabled(&self, enabled: bool) -> Result<(), String> {
        self.call::<Ignored>("setBackEnabled", BackArgs { enabled })
            .map(drop)
    }

    /// Show the native tab bar as `chrome` says. Its taps come back as [`MobileEvent::Tab`].
    #[cfg(target_os = "ios")]
    pub fn set_chrome(&self, chrome: &Chrome) -> Result<(), String> {
        self.call::<Ignored>("setChrome", chrome).map(drop)
    }

    /// Start Ferry again in a new process. Android only: iOS doesn't let an app relaunch
    /// itself. Shut the node down first; the process ends without running Rust's exit code.
    #[cfg(target_os = "android")]
    pub fn restart(&self) -> Result<(), String> {
        self.call::<Ignored>("restart", ()).map(drop)
    }

    /// Start or update the transfer notification (and foreground service), or stop it with
    /// `None`.
    pub fn set_transfer(&self, status: Option<&TransferStatus>) -> Result<(), String> {
        self.call::<Ignored>(
            "setTransfer",
            TransferArgs {
                active: status.is_some(),
                status,
            },
        )
        .map(drop)
    }
}

pub trait FerryMobileExt<R: Runtime> {
    fn ferry_mobile(&self) -> &FerryMobile<R>;
}

impl<R: Runtime, T: Manager<R>> FerryMobileExt<R> for T {
    fn ferry_mobile(&self) -> &FerryMobile<R> {
        self.state::<FerryMobile<R>>().inner()
    }
}

pub fn init<R: Runtime>() -> TauriPlugin<R> {
    Builder::new("ferry-mobile")
        .setup(|app, api| {
            #[cfg(target_os = "android")]
            let handle = api.register_android_plugin(PLUGIN_IDENTIFIER, "FerryMobilePlugin")?;
            #[cfg(target_os = "ios")]
            let handle = api.register_ios_plugin(init_plugin_ferry_mobile)?;
            app.manage(FerryMobile(handle));
            Ok(())
        })
        .build()
}
