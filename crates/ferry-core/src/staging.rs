// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
//! Where a save writes its files before they appear under their real names.

use std::{
    io::{self, Write},
    path::{Path, PathBuf},
};

const PREFIX: &str = ".ferry-";
const SUFFIX: &str = ".part";
/// How many fresh names a save tries before giving up (see [`Staging::create`]).
const ATTEMPTS: usize = 16;

/// A save's own hidden folder in its destination. Files are written into it and renamed into
/// place once complete, so an interrupted save leaves no truncated file under a real name. It
/// is in the destination itself so that the rename never crosses a drive.
///
/// Its name is random and the folder is created exclusively, so it is never anything already
/// there or another save's folder, and it is never one of the names the save writes. Nothing
/// but this save writes into it, and nothing else is removed with it.
///
/// It goes when the save finishes, fails or is cancelled (dropped). Its record in Ferry's data
/// folder goes only when it finishes: one dropped mid-save may still get the file being
/// written (the store creates its folder again), and one left by a crash wasn't removed at
/// all, so the next start removes what the remaining records list ([`clear_leftovers`]).
pub(crate) struct Staging {
    dir: Option<tempfile::TempDir>,
    record: Option<PathBuf>,
}

impl Staging {
    /// Create a staging folder in `dest`, recorded in `records`. `taken` says whether a name
    /// is one the save writes in `dest` (compared case-insensitively, as file systems may).
    pub(crate) fn create(
        dest: &Path,
        records: &Path,
        taken: impl Fn(&str) -> bool,
    ) -> io::Result<Self> {
        for _ in 0..ATTEMPTS {
            let dir = tempfile::Builder::new()
                .prefix(PREFIX)
                .suffix(SUFFIX)
                .tempdir_in(dest)?;
            let name = dir.path().file_name().unwrap_or_default().to_string_lossy();
            if taken(&name) {
                continue; // dropping `dir` removes it
            }
            let record = match record(records, dir.path()) {
                Ok(record) => Some(record),
                Err(e) => {
                    // Saving works without it; only a crash would leave the folder behind.
                    tracing::warn!("could not record {}: {e}", dir.path().display());
                    None
                }
            };
            return Ok(Self {
                dir: Some(dir),
                record,
            });
        }
        Err(io::Error::new(
            io::ErrorKind::AlreadyExists,
            "found no free name for saving",
        ))
    }

    pub(crate) fn path(&self) -> &Path {
        self.dir.as_ref().expect("present until dropped").path()
    }

    /// Remove the folder, empty once every file is in place, and its record.
    pub(crate) fn finish(mut self) -> io::Result<()> {
        // The record stays if the folder does, so the next start tries again.
        let record = self.record.take();
        self.dir.take().expect("present until dropped").close()?;
        match record {
            Some(record) => remove_record(&record),
            None => Ok(()),
        }
    }
}

impl Drop for Staging {
    fn drop(&mut self) {
        if let Some(dir) = self.dir.take()
            && let Err(e) = dir.close()
        {
            tracing::warn!("could not remove a folder used for saving: {e}");
        }
    }
}

/// Write a record of `dir` into `records` and return the record's path.
fn record(records: &Path, dir: &Path) -> io::Result<PathBuf> {
    let text = dir
        .to_str()
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidData, "path is not UTF-8"))?;
    std::fs::create_dir_all(records)?;
    let mut file = tempfile::Builder::new().tempfile_in(records)?;
    file.write_all(text.as_bytes())?;
    file.as_file().sync_all()?;
    file.into_temp_path().keep().map_err(|e| e.error)
}

fn remove_record(record: &Path) -> io::Result<()> {
    match std::fs::remove_file(record) {
        Err(e) if e.kind() != io::ErrorKind::NotFound => Err(e),
        _ => Ok(()),
    }
}

/// Whether `path` can be a staging folder: an absolute path ending in a name only
/// [`Staging::create`] makes. A record is checked before its folder is removed, so a damaged
/// record can't remove anything else.
fn is_staging_path(path: &Path) -> bool {
    path.is_absolute()
        && path.file_name().and_then(|n| n.to_str()).is_some_and(|n| {
            n.len() > PREFIX.len() + SUFFIX.len()
                && n.starts_with(PREFIX)
                && n.ends_with(SUFFIX)
                && n[PREFIX.len()..n.len() - SUFFIX.len()]
                    .chars()
                    .all(|c| c.is_ascii_alphanumeric())
        })
}

/// Remove the staging folders that saves interrupted by a crash left, as their records in
/// `records` list them. Only call this while no save runs: when the node starts.
pub(crate) fn clear_leftovers(records: &Path) {
    let Ok(entries) = std::fs::read_dir(records) else {
        return; // none recorded yet
    };
    for entry in entries.filter_map(Result::ok) {
        let record = entry.path();
        let dir = std::fs::read_to_string(&record)
            .ok()
            .map(PathBuf::from)
            .filter(|dir| is_staging_path(dir));
        if let Some(dir) = &dir {
            // A link there isn't followed: only the link would go.
            let removed = match dir.symlink_metadata() {
                Ok(meta) if meta.is_dir() => std::fs::remove_dir_all(dir),
                Ok(_) => std::fs::remove_file(dir),
                Err(e) => Err(e),
            };
            match removed {
                Ok(()) => tracing::info!("removed {}, left by an interrupted save", dir.display()),
                // Gone already, or on a drive that isn't there: nothing more to do.
                Err(e) if e.kind() == io::ErrorKind::NotFound => {}
                Err(e) => {
                    tracing::warn!("could not remove {}: {e}", dir.display());
                    continue; // tried again at the next start
                }
            }
        }
        if let Err(e) = remove_record(&record) {
            tracing::warn!("could not remove {}: {e}", record.display());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entries(dir: &Path) -> Vec<String> {
        let mut names: Vec<_> = std::fs::read_dir(dir)
            .map(|d| {
                d.map(|e| e.unwrap().file_name().into_string().unwrap())
                    .collect()
            })
            .unwrap_or_default();
        names.sort();
        names
    }

    #[test]
    fn finishing_removes_the_folder_and_its_record() {
        let tmp = tempfile::tempdir().unwrap();
        let (dest, records) = (tmp.path().join("dest"), tmp.path().join("records"));
        std::fs::create_dir_all(&dest).unwrap();
        let staging = Staging::create(&dest, &records, |_| false).unwrap();
        assert!(is_staging_path(staging.path()), "{:?}", staging.path());
        assert_eq!(entries(&dest).len(), 1);
        assert_eq!(entries(&records).len(), 1);
        staging.finish().unwrap();
        assert!(entries(&dest).is_empty());
        assert!(entries(&records).is_empty());
    }

    #[test]
    fn a_dropped_save_removes_its_folder_and_the_next_start_its_record() {
        let tmp = tempfile::tempdir().unwrap();
        let (dest, records) = (tmp.path().join("dest"), tmp.path().join("records"));
        std::fs::create_dir_all(&dest).unwrap();
        let staging = Staging::create(&dest, &records, |_| false).unwrap();
        let path = staging.path().to_owned();
        std::fs::write(path.join("0"), b"partial").unwrap();
        drop(staging);
        assert!(entries(&dest).is_empty());
        assert_eq!(entries(&records).len(), 1);
        // The store may still be writing the file it was given, into a folder of its making.
        std::fs::create_dir_all(&path).unwrap();
        std::fs::write(path.join("0"), b"late").unwrap();
        clear_leftovers(&records);
        assert!(entries(&dest).is_empty());
        assert!(entries(&records).is_empty());
    }

    #[test]
    fn names_the_save_writes_are_never_used() {
        let tmp = tempfile::tempdir().unwrap();
        let records = tmp.path().join("records");
        let dest = tmp.path().join("dest");
        std::fs::create_dir_all(&dest).unwrap();
        let rejected = std::sync::Mutex::new(Vec::new());
        let staging = Staging::create(&dest, &records, |name| {
            let mut rejected = rejected.lock().unwrap();
            let refuse = rejected.len() < 3;
            if refuse {
                rejected.push(name.to_owned());
            }
            refuse
        })
        .unwrap();
        let rejected = rejected.into_inner().unwrap();
        assert_eq!(rejected.len(), 3);
        let name = staging.path().file_name().unwrap().to_str().unwrap();
        assert!(!rejected.iter().any(|r| r == name));
        // The refused folders were removed, and only the one in use is recorded.
        assert_eq!(entries(&dest), [name]);
        assert_eq!(entries(&records).len(), 1);

        assert!(Staging::create(&dest, &records, |_| true).is_err());
        assert_eq!(entries(&dest), [name]);
    }

    #[test]
    fn a_folder_left_by_a_crash_is_removed_at_the_next_start() {
        let tmp = tempfile::tempdir().unwrap();
        let (dest, records) = (tmp.path().join("dest"), tmp.path().join("records"));
        std::fs::create_dir_all(dest.join("Photos")).unwrap();
        let staging = Staging::create(&dest, &records, |_| false).unwrap();
        std::fs::write(staging.path().join("0"), b"partial").unwrap();
        std::mem::forget(staging); // as if the app had stopped mid-save
        assert_eq!(entries(&dest).len(), 2);

        // Records that don't name a staging folder remove nothing but themselves.
        for (i, bad) in [
            dest.join("Photos"),
            dest.clone(),
            PathBuf::from(".ferry-abc.part"),
            dest.join(".ferry-../x.part"),
            dest.join(".ferry-.part"),
        ]
        .iter()
        .enumerate()
        {
            std::fs::write(records.join(format!("bad{i}")), bad.to_str().unwrap()).unwrap();
        }
        std::fs::write(
            records.join("gone"),
            dest.join(".ferry-gone.part").to_str().unwrap(),
        )
        .unwrap();

        clear_leftovers(&records);
        assert_eq!(entries(&dest), ["Photos"]);
        assert!(entries(&records).is_empty());
        // Nothing recorded: nothing to do.
        clear_leftovers(&tmp.path().join("none"));
    }
}
