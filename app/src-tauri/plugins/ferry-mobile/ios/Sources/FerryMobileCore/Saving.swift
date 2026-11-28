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
  /// instant and takes no extra space. Ferry deletes its own copy once the save is on record.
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

    let name = FileNames.available(file.lastPathComponent) { candidate in
      fileManager.fileExists(atPath: dir.appending(path: candidate).path(percentEncoded: false))
    }
    let target = dir.appending(path: name, directoryHint: .notDirectory)
    do {
      try fileManager.copyItem(at: file, to: target)
    } catch {
      throw FerryError("Couldn't save \(file.lastPathComponent): \(error.localizedDescription)")
    }
    return SavedFile(uri: target.absoluteString, name: name)
  }
}
