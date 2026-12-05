// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import Foundation

/// A received file once it is in Documents, where the Files app shows it.
public struct SavedFile: Codable, Equatable, Sendable {
  /// Its `file://` URL.
  public let uri: String
  /// The name it was saved under: ` (1)` is added when the name is taken.
  public let name: String
}

/// Saving received files into the app's Documents folder (Files › On My iPhone › Ferry), the
/// iOS counterpart of copying them into Android's Downloads.
public enum Saving {
  /// Copy `file` into `relativeDir` (such as `Ferry/Trip/Day 1/`, see `phone::DOWNLOADS_DIR`)
  /// of `documents`. Received files are on the same volume, so the copy is an APFS clone: it is
  /// instant and takes no extra space. Ferry deletes its own copy once the save is on record
  /// (the blob store's clone goes at its next garbage collection).
  public static func save(
    file: URL, relativeDir: String, documents: URL, fileManager: FileManager = .default
  ) throws -> SavedFile {
    let parts = relativeDir.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    guard !parts.isEmpty, parts.allSatisfy({ $0 != "." && $0 != ".." && !$0.contains("\\") })
    else {
      throw FerryError("Ferry can't save a file in \(relativeDir).")
    }
    var dir = documents
    for part in parts { dir.append(path: part, directoryHint: .isDirectory) }
    try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

    // Saves run side by side, so a name that was free can be taken by the time the copy
    // starts. The copy never overwrites; when it finds the name taken, it takes the next one.
    var lost = Set<String>()
    while true {
      let name = FileNames.available(file.lastPathComponent) { candidate in
        lost.contains(candidate)
          || fileManager.fileExists(atPath: dir.appending(path: candidate).path(percentEncoded: false))
      }
      let target = dir.appending(path: name, directoryHint: .notDirectory)
      do {
        try fileManager.copyItem(at: file, to: target)
        return SavedFile(uri: target.absoluteString, name: name)
      } catch CocoaError.fileWriteFileExists where lost.count < 100 {
        lost.insert(name)
      } catch {
        throw FerryError("Couldn't save \(file.lastPathComponent): \(error.localizedDescription)")
      }
    }
  }
}
