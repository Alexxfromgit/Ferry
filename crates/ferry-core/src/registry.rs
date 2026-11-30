// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! Small JSON registry of shares and downloads, so both survive a restart.
//!
//! Blob data itself lives in the iroh-blobs store, and each share's full file list lives in its
//! own file (`shares/<id>.json`), so this registry stays small however many files are shared.

use std::{
    collections::BTreeMap,
    path::{Path, PathBuf},
};

use serde::{Deserialize, Serialize};

use crate::{
    events::ConnectionKind,
    link::{FileEntry, ShareToken},
    util,
};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareInfo {
    /// Hex BLAKE3 hash of the collection root; also the share id.
    pub id: String,
    pub name: String,
    /// Local paths that were shared (files are served from there, not copied).
    pub source_paths: Vec<PathBuf>,
    /// Number of files; the list itself is read with `Node::share_files` when needed.
    #[serde(default)]
    pub file_count: usize,
    pub total_size: u64,
    pub created_at: u64,
    /// Filled in whenever a share is read (empty on disk): the link to send.
    #[serde(default)]
    pub link: String,
    /// The share's short code (`K7X2QP9A4MZT`), filled in like `link`.
    #[serde(default)]
    pub code: String,
    /// Whether recipients need a password, filled in like `link`.
    #[serde(default)]
    pub locked: bool,
    /// Items in the selection that were not shared, so the user can be told. At most
    /// [`MAX_SKIPPED_LISTED`] are listed; `skipped_count` is the full number.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub skipped: Vec<SkippedItem>,
    #[serde(default, skip_serializing_if = "is_zero")]
    pub skipped_count: usize,
    /// Turned off by the user: not served, but kept so it can be turned on again.
    #[serde(default, skip_serializing_if = "is_false")]
    pub paused: bool,
}

pub const MAX_SKIPPED_LISTED: usize = 100;

fn is_zero(n: &usize) -> bool {
    *n == 0
}

fn is_false(b: &bool) -> bool {
    !*b
}

/// Why something in a shared selection was left out.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum SkipReason {
    /// Files the OS creates by itself (`.DS_Store`, `Thumbs.db`, `desktop.ini`, …).
    SystemFile,
    /// Symbolic links and junctions (not followed, so nothing outside the selection is shared).
    Link,
    /// A folder with no files in it; folders only exist through the files they contain.
    EmptyFolder,
    /// Could not be read (permissions, file in use, vanished while scanning).
    Unreadable,
    /// Not a regular file (device, socket, pipe).
    NotAFile,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SkippedItem {
    /// Path relative to the shared item's parent, `/`-separated (e.g. `Photos/.DS_Store`).
    pub name: String,
    pub reason: SkipReason,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DownloadStatus {
    Connecting,
    Downloading,
    Exporting,
    Completed,
    /// Stopped by the user; partial data is kept so it can resume.
    Paused,
    Failed,
}

impl DownloadStatus {
    pub fn is_active(self) -> bool {
        matches!(self, Self::Connecting | Self::Downloading | Self::Exporting)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DownloadInfo {
    /// Hex BLAKE3 hash of the collection root; also the download id.
    pub id: String,
    /// The sender's full link (device and share token), used to reconnect when resuming.
    /// Empty for downloads started by Ferry 0.3 and earlier, which can't be resumed.
    #[serde(default)]
    pub link: String,
    /// The sender's home relay, when a short link's lookup gave one the sender signed. Kept
    /// so resuming can reach the sender the same way, even where address lookup can't.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub relay: Option<String>,
    pub dest_dir: PathBuf,
    pub name: String,
    pub status: DownloadStatus,
    pub done_bytes: u64,
    pub total_bytes: u64,
    pub created_at: u64,
    /// Final location (file or folder) once completed.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub saved_path: Option<PathBuf>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
    /// Top-level names chosen in `dest_dir` when saving started (original → saved as), so a
    /// retried save writes to the same place instead of creating `Name (1)`.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub export_names: Option<BTreeMap<String, String>>,
    // Runtime-only fields below.
    #[serde(default)]
    pub bytes_per_sec: u64,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub eta_secs: Option<u64>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub connection: Option<ConnectionKind>,
}

#[derive(Debug, Default, Clone, Serialize, Deserialize)]
pub struct Registry {
    #[serde(default)]
    pub shares: Vec<ShareInfo>,
    #[serde(default)]
    pub downloads: Vec<DownloadInfo>,
    /// Who may fetch each share (share id → access), kept apart from [`ShareInfo`] so the
    /// secrets in it never reach the UI.
    #[serde(default)]
    pub access: BTreeMap<String, ShareAccess>,
    /// Short codes still to be removed from the link service (of removed shares, or of all
    /// shares when short links were turned off), kept until the service confirms.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub link_removals: Vec<String>,
    /// The shares' codes were taken off the link service because relays were turned off, and
    /// none has been registered since. Saves sending those removals on every start.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub links_withdrawn: bool,
}

/// The secrets that guard one share.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareAccess {
    /// Named by the share's link; whoever presents it may ask for the share.
    pub token: ShareToken,
    /// Argon2id hash (PHC string) of the share's password, if it is locked.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub password: Option<String>,
    /// Devices (endpoint ids, hex) that gave the password of a locked share, oldest first, at
    /// most [`MAX_SAVED_GRANTS`]. They may fetch the share until it is removed or its password
    /// changes, so their downloads resume without asking again.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub grants: Vec<String>,
}

/// Devices remembered per locked share; the oldest is forgotten first.
pub const MAX_SAVED_GRANTS: usize = 256;

impl ShareAccess {
    /// Access for a new share: a fresh token, no password, nobody granted yet.
    pub fn generate() -> Self {
        Self {
            token: ShareToken::generate(),
            password: None,
            grants: Vec::new(),
        }
    }

    /// Remember a device; returns whether that changed anything.
    pub fn grant(&mut self, device: String) -> bool {
        if self.grants.contains(&device) {
            return false;
        }
        if self.grants.len() >= MAX_SAVED_GRANTS {
            self.grants.remove(0);
        }
        self.grants.push(device);
        true
    }
}

/// File lists found inside a registry written by an older version (share id → files). They are
/// moved into per-share files on start.
pub type LegacyFileLists = Vec<(String, Vec<FileEntry>)>;

impl Registry {
    /// Load the registry. A file that can't be read is set aside as `registry.json.corrupt-<time>`
    /// and an empty registry is used, so a damaged file never stops Ferry from starting.
    pub fn load(path: &Path) -> anyhow::Result<(Self, LegacyFileLists)> {
        let bytes = match std::fs::read(path) {
            Ok(bytes) => bytes,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                return Ok((Self::default(), Vec::new()));
            }
            Err(e) => return Err(e.into()),
        };
        let parsed = serde_json::from_slice::<serde_json::Value>(&bytes).and_then(|mut value| {
            let legacy = take_legacy_files(&mut value);
            serde_json::from_value::<Registry>(value).map(|registry| (registry, legacy))
        });
        match parsed {
            Ok((mut registry, legacy)) => {
                for (id, files) in &legacy {
                    if let Some(share) = registry.shares.iter_mut().find(|s| &s.id == id) {
                        share.file_count = files.len();
                    }
                }
                Ok((registry, legacy))
            }
            Err(e) => {
                let aside = path.with_extension(format!("json.corrupt-{}", util::now_unix()));
                tracing::warn!(
                    "registry {} is damaged ({e}); keeping a copy at {} and starting empty",
                    path.display(),
                    aside.display()
                );
                std::fs::rename(path, &aside).ok();
                Ok((Self::default(), Vec::new()))
            }
        }
    }

    /// Serialized form for disk, without runtime-only fields.
    pub fn to_json(&self) -> anyhow::Result<Vec<u8>> {
        let mut copy = self.clone();
        for share in &mut copy.shares {
            share.link.clear();
            share.code.clear();
            share.locked = false;
        }
        for download in &mut copy.downloads {
            download.bytes_per_sec = 0;
            download.eta_secs = None;
            download.connection = None;
        }
        Ok(serde_json::to_vec_pretty(&copy)?)
    }

    pub fn share(&self, id: &str) -> Option<&ShareInfo> {
        self.shares.iter().find(|s| s.id == id)
    }

    pub fn download_mut(&mut self, id: &str) -> Option<&mut DownloadInfo> {
        self.downloads.iter_mut().find(|d| d.id == id)
    }
}

/// Remove `files` arrays from shares in an older registry and return them.
fn take_legacy_files(value: &mut serde_json::Value) -> LegacyFileLists {
    let Some(shares) = value.get_mut("shares").and_then(|s| s.as_array_mut()) else {
        return Vec::new();
    };
    shares
        .iter_mut()
        .filter_map(|share| {
            let obj = share.as_object_mut()?;
            let id = obj.get("id")?.as_str()?.to_string();
            let files = obj.remove("files")?;
            let files: Vec<FileEntry> = serde_json::from_value(files).ok()?;
            Some((id, files))
        })
        .collect()
}

/// One entry of a share's file list on disk: a [`FileEntry`] plus where it was read from.
/// Readers that only need names and sizes read the same file as [`FileEntry`]s; the extra
/// field is ignored.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ListedFile {
    pub name: String,
    pub size: u64,
    /// Index into the share's `source_paths` of the item this file was read from. Recorded
    /// when a share has several items, since two of them can have the same name (folders with
    /// the same name are merged). `None` in lists written before it was recorded, and for
    /// shares of a single item.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub source: Option<usize>,
}

impl From<FileEntry> for ListedFile {
    fn from(file: FileEntry) -> Self {
        Self {
            name: file.name,
            size: file.size,
            source: None,
        }
    }
}

/// Each share's full file list, one JSON file per share, written once when the share is made.
#[derive(Clone)]
pub struct FileLists {
    dir: PathBuf,
}

impl FileLists {
    pub fn new(dir: PathBuf) -> Self {
        Self { dir }
    }

    fn path(&self, id: &str) -> PathBuf {
        self.dir.join(format!("{id}.json"))
    }

    pub fn write(&self, id: &str, files: &[ListedFile]) -> anyhow::Result<()> {
        std::fs::create_dir_all(&self.dir)?;
        util::write_atomic(&self.path(id), &serde_json::to_vec(files)?)
    }

    /// Names and sizes only.
    pub fn read(&self, id: &str) -> anyhow::Result<Vec<FileEntry>> {
        self.read_as(id)
    }

    /// Names and sizes, and where each file was read from.
    pub fn read_listed(&self, id: &str) -> anyhow::Result<Vec<ListedFile>> {
        self.read_as(id)
    }

    fn read_as<T: serde::de::DeserializeOwned>(&self, id: &str) -> anyhow::Result<Vec<T>> {
        let bytes = std::fs::read(self.path(id))
            .map_err(|e| anyhow::anyhow!("the file list of this share is missing ({e})"))?;
        Ok(serde_json::from_slice(&bytes)?)
    }

    pub fn remove(&self, id: &str) {
        std::fs::remove_file(self.path(id)).ok();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn damaged_registry_is_set_aside() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("registry.json");
        std::fs::write(&path, b"{ not json").unwrap();
        let (registry, _) = Registry::load(&path).unwrap();
        assert!(registry.shares.is_empty());
        assert!(!path.exists());
        assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 1);
    }

    #[test]
    fn file_lists_of_older_registries_are_taken_out() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("registry.json");
        let old = r#"{"shares": [{"id": "abc", "name": "A", "sourcePaths": [], "totalSize": 3,
            "createdAt": 1, "files": [{"name": "A/x", "size": 1}, {"name": "A/y", "size": 2}]}],
            "downloads": []}"#;
        std::fs::write(&path, old).unwrap();
        let (registry, legacy) = Registry::load(&path).unwrap();
        assert_eq!(registry.shares[0].file_count, 2);
        assert_eq!(legacy.len(), 1);
        assert_eq!(legacy[0].0, "abc");
        assert_eq!(legacy[0].1.len(), 2);
        // Saved again without the list.
        let json = String::from_utf8(registry.to_json().unwrap()).unwrap();
        assert!(!json.contains("A/x"));
    }

    #[test]
    fn registries_from_ferry_0_3_still_load() {
        // A 0.3.0 registry: downloads have a `ticket` instead of a `link`, and there is no
        // `access` section.
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("registry.json");
        let old = r#"{"shares": [{"id": "abc", "name": "A", "sourcePaths": [], "fileCount": 1,
            "totalSize": 3, "createdAt": 1}],
            "downloads": [{"id": "def", "ticket": "blobabc", "destDir": "/tmp", "name": "B",
            "status": "paused", "doneBytes": 1, "totalBytes": 2, "createdAt": 1}]}"#;
        std::fs::write(&path, old).unwrap();
        let (registry, _) = Registry::load(&path).unwrap();
        assert!(path.exists(), "nothing was set aside");
        assert_eq!(registry.shares.len(), 1);
        assert_eq!(registry.downloads.len(), 1);
        assert!(registry.downloads[0].link.is_empty());
        assert!(registry.access.is_empty());
    }

    #[test]
    fn saved_grants_are_bounded() {
        let mut access = ShareAccess::generate();
        assert!(access.grant("first".into()));
        assert!(!access.grant("first".into()));
        for i in 0..MAX_SAVED_GRANTS {
            access.grant(i.to_string());
        }
        assert_eq!(access.grants.len(), MAX_SAVED_GRANTS);
        assert!(
            !access.grants.contains(&"first".to_string()),
            "the oldest goes first"
        );
    }

    #[test]
    fn file_lists_keep_sources_and_read_without_them() {
        let dir = tempfile::tempdir().unwrap();
        let lists = FileLists::new(dir.path().join("shares"));
        let listed = vec![
            ListedFile {
                name: "Photos/x.jpg".into(),
                size: 2,
                source: Some(1),
            },
            ListedFile {
                name: "b.txt".into(),
                size: 3,
                source: None,
            },
        ];
        lists.write("abc", &listed).unwrap();
        assert_eq!(lists.read_listed("abc").unwrap(), listed);
        let plain = lists.read("abc").unwrap();
        assert_eq!(plain[0].name, "Photos/x.jpg");
        assert_eq!(plain[1].size, 3);
    }
}

#[cfg(test)]
mod size_probe {
    use super::*;

    /// Not a regular test: measures the registry and file-list costs of one very large share.
    /// Run with .
    #[test]
    #[ignore]
    fn large_share_cost() {
        let files: Vec<FileEntry> = (0..100_000)
            .map(|i| FileEntry {
                name: format!(
                    "Photo library/{}/{:02}/IMG_{i:06}.HEIC",
                    2000 + i % 25,
                    i % 12 + 1
                ),
                size: 3_000_000 + i as u64,
            })
            .collect();
        let registry = Registry {
            shares: vec![ShareInfo {
                id: "0".repeat(64),
                name: "Photo library".into(),
                source_paths: vec![PathBuf::from("C:/Users/example/Pictures/Photo library")],
                file_count: files.len(),
                total_size: 0,
                created_at: 0,
                link: String::new(),
                code: String::new(),
                locked: false,
                skipped: Vec::new(),
                skipped_count: 0,
                paused: false,
            }],
            downloads: Vec::new(),
            access: BTreeMap::new(),
            link_removals: Vec::new(),
            links_withdrawn: false,
        };
        let dir = tempfile::tempdir().unwrap();
        let lists = FileLists::new(dir.path().join("shares"));
        let listed: Vec<ListedFile> = files.into_iter().map(ListedFile::from).collect();
        let t = std::time::Instant::now();
        lists.write(&registry.shares[0].id, &listed).unwrap();
        let list_write = t.elapsed();
        let path = dir.path().join("registry.json");
        let t = std::time::Instant::now();
        let json = registry.to_json().unwrap();
        crate::util::write_atomic(&path, &json).unwrap();
        let save = t.elapsed();
        let t = std::time::Instant::now();
        let _ = Registry::load(&path).unwrap();
        let load = t.elapsed();
        let ipc = serde_json::to_vec(&registry.shares).unwrap();
        println!(
            "file list written once in {list_write:?}; registry {} bytes, each save {save:?}, load {load:?}; list_shares payload {} bytes",
            json.len(),
            ipc.len()
        );
    }
}
