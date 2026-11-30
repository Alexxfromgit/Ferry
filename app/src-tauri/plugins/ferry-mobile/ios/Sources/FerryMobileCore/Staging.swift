// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import Foundation

/// The result of copying picked items into Ferry's storage.
public struct Staged: Codable, Equatable, Sendable {
  /// One path per item that had files: a file, or a folder.
  public let paths: [String]
  /// Picked folders that had no files.
  public let skipped: Int
}

/// Copies files and folders the user picked (or shared to Ferry from another app) into Ferry's
/// own storage, where Ferry serves them for as long as the share exists. iOS lends picked files
/// only for a while, so they're copied right away, as on Android (`Staging.kt`).
public struct Staging {
  /// Room left over after copying, so sharing never fills the phone completely.
  public static let spaceMargin: Int64 = 64 * 1024 * 1024

  let fileManager: FileManager
  /// Free space for `dest`, or `nil` to ask the volume. Set by tests.
  let freeSpace: Int64?

  public init(fileManager: FileManager = .default, freeSpace: Int64? = nil) {
    self.fileManager = fileManager
    self.freeSpace = freeSpace
  }

  private struct Entry {
    let source: URL
    /// Path below the item's folder (or the item's own name for a single file).
    let path: String
    let size: Int64
  }

  private struct Item {
    let name: String
    let isFolder: Bool
    let files: [Entry]
  }

  /// Copy every item into `dest`, which must exist and be empty. Reports progress as (bytes
  /// copied, bytes in total). Fails before copying anything when there isn't room.
  public func copy(
    _ sources: [URL], into dest: URL, progress: (Int64, Int64) -> Void
  ) throws -> Staged {
    let items = try sources.map(describe)
    let total = items.reduce(Int64(0)) { sum, item in sum + item.files.reduce(0) { $0 + $1.size } }
    let free = try freeSpace ?? available(at: dest)
    if total + Self.spaceMargin > free {
      throw FerryError(
        "There isn't enough free space on this iPhone: sharing needs \(humanBytes(total)), "
          + "and \(humanBytes(free)) is free.")
    }
    let budget = free - Self.spaceMargin
    var done: Int64 = 0
    var skipped = 0
    var taken = Set<String>()
    var paths: [String] = []
    var lastReport = ContinuousClock.now
    progress(done, total)
    for item in items {
      if item.files.isEmpty {
        skipped += 1
        continue
      }
      // Two picked items may have the same name; the second becomes "name (2)".
      let top = FileNames.unique(item.name, taken: &taken)
      let root = dest.appending(path: top, directoryHint: item.isFolder ? .isDirectory : .notDirectory)
      for entry in item.files {
        if done + entry.size > budget {
          throw FerryError(
            "There isn't enough free space on this iPhone to share \(item.name): it is larger "
              + "than \(humanBytes(budget)).")
        }
        let target = item.isFolder ? root.appending(path: entry.path) : root
        try fileManager.createDirectory(
          at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
          // A clone where the volume allows it, so copying from Ferry's own inbox is instant.
          try fileManager.copyItem(at: entry.source, to: target)
        } catch {
          throw FerryError("Couldn't copy \(entry.path): \(error.localizedDescription)")
        }
        done += entry.size
        if ContinuousClock.now - lastReport > .milliseconds(250) {
          lastReport = .now
          progress(done, max(total, done))
        }
      }
      paths.append(root.path(percentEncoded: false))
    }
    progress(done, max(total, done))
    if paths.isEmpty {
      throw FerryError("There's nothing to share: the selection has no files.")
    }
    return Staged(paths: paths, skipped: skipped)
  }

  private func describe(_ url: URL) throws -> Item {
    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .nameKey])
    let name = FileNames.clean(values?.name ?? url.lastPathComponent)
    guard values?.isDirectory == true else {
      guard fileManager.isReadableFile(atPath: url.path(percentEncoded: false)) else {
        throw FerryError("Ferry can't read \(name).")
      }
      return Item(
        name: name, isFolder: false,
        files: [Entry(source: url, path: name, size: Int64(values?.fileSize ?? 0))])
    }
    return Item(name: name, isFolder: true, files: try walk(url, prefix: ""))
  }

  /// Every file below `folder`, with paths relative to the picked folder. Names are cleaned and
  /// made unique within each folder, so no copy overwrites another.
  private func walk(_ folder: URL, prefix: String) throws -> [Entry] {
    let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .nameKey, .isSymbolicLinkKey]
    let children: [URL]
    do {
      children = try fileManager.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: keys, options: [])
    } catch {
      throw FerryError("Couldn't read the folder \(folder.lastPathComponent).")
    }
    var taken = Set<String>()
    var out: [Entry] = []
    for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      let values = try? child.resourceValues(forKeys: Set(keys))
      // A link could point anywhere, Ferry's private files included.
      if values?.isSymbolicLink == true { continue }
      let name = FileNames.unique(
        FileNames.clean(values?.name ?? child.lastPathComponent), taken: &taken)
      let path = prefix.isEmpty ? name : "\(prefix)/\(name)"
      if values?.isDirectory == true {
        out += try walk(child, prefix: path)
      } else {
        out.append(Entry(source: child, path: path, size: Int64(values?.fileSize ?? 0)))
      }
    }
    return out
  }

  private func available(at url: URL) throws -> Int64 {
    let values = try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
    return values.volumeAvailableCapacityForImportantUsage ?? 0
  }
}
