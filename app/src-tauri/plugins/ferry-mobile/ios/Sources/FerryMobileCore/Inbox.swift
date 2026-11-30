// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import Foundation

/// Files shared to Ferry from other apps' share sheets. The Share Extension can't run Ferry's
/// engine, so it copies what it is given into the App Group's `Incoming` folder, one folder per
/// share sheet use (a batch), and the app picks the batches up when it next runs. A batch is
/// only taken once the extension marked it complete, so a half-copied one is never shared.
public struct Inbox: Sendable {
  public let root: URL
  private static let completeMarker = ".complete"
  private static let takenPrefix = "taken-"

  public init(root: URL) {
    self.root = root
  }

  /// The inbox in the App Group's container, if the app has the group.
  public static var shared: Inbox? {
    FileManager.default
      .containerURL(forSecurityApplicationGroupIdentifier: FerryShared.appGroup)
      .map { Inbox(root: $0.appending(path: "Incoming", directoryHint: .isDirectory)) }
  }

  // ----------------------------------------------------------------- extension

  /// A new, empty folder for one batch.
  public func newBatch() throws -> URL {
    let batch = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: batch, withIntermediateDirectories: true)
    return batch
  }

  /// Where to copy a shared item named `name` in `batch`: a clean name, unique in the batch.
  public func destination(for name: String, in batch: URL) -> URL {
    let taken = Set(
      ((try? FileManager.default.contentsOfDirectory(atPath: batch.path(percentEncoded: false)))
        ?? []).map { $0.lowercased() })
    var names = taken
    return batch.appending(path: FileNames.unique(FileNames.clean(name), taken: &names))
  }

  /// Every item is in place: the app may take the batch.
  public func complete(_ batch: URL) throws {
    try Data().write(to: batch.appending(path: Self.completeMarker))
  }

  // ----------------------------------------------------------------------- app

  /// Complete batches not taken yet, oldest first, each as the URLs of its items. Each is
  /// renamed so it is handed over once; [discard] deletes it after it is shared.
  public func takeBatches() -> [[URL]] {
    let fm = FileManager.default
    guard
      let batches = try? fm.contentsOfDirectory(
        at: root, includingPropertiesForKeys: [.creationDateKey], options: [])
    else { return [] }
    let ready =
      batches
      .filter { !$0.lastPathComponent.hasPrefix(Self.takenPrefix) }
      .filter { fm.fileExists(atPath: $0.appending(path: Self.completeMarker).path(percentEncoded: false)) }
      .sorted { created($0) < created($1) }
    return ready.compactMap { batch in
      let taken = root.appending(
        path: Self.takenPrefix + batch.lastPathComponent, directoryHint: .isDirectory)
      guard (try? fm.moveItem(at: batch, to: taken)) != nil else { return nil }
      let items =
        ((try? fm.contentsOfDirectory(at: taken, includingPropertiesForKeys: nil)) ?? [])
        .filter { $0.lastPathComponent != Self.completeMarker }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
      if items.isEmpty {
        try? fm.removeItem(at: taken)
        return nil
      }
      return items
    }
  }

  /// Whether `url` is an item of a batch in this inbox.
  public func contains(_ url: URL) -> Bool {
    url.isInside(root)
  }

  /// Delete a taken batch's item, and the batch once it is empty.
  public func discard(_ item: URL) {
    guard contains(item) else { return }
    let fm = FileManager.default
    try? fm.removeItem(at: item)
    let batch = item.deletingLastPathComponent()
    let left = (try? fm.contentsOfDirectory(atPath: batch.path(percentEncoded: false))) ?? []
    if left.allSatisfy({ $0 == Self.completeMarker }) { try? fm.removeItem(at: batch) }
  }

  /// At app start: batches taken by an earlier run that never got shared (Ferry closed in
  /// between) are offered again, and batches the extension never completed (it was ended
  /// part way) are deleted once they are a day old.
  public func recover(now: Date = .now) {
    let fm = FileManager.default
    guard let batches = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    else { return }
    for batch in batches {
      let name = batch.lastPathComponent
      if name.hasPrefix(Self.takenPrefix) {
        let back = root.appending(
          path: String(name.dropFirst(Self.takenPrefix.count)), directoryHint: .isDirectory)
        try? fm.moveItem(at: batch, to: back)
      } else if !fm.fileExists(atPath: batch.appending(path: Self.completeMarker).path(percentEncoded: false)),
        now.timeIntervalSince(created(batch)) > 24 * 60 * 60
      {
        try? fm.removeItem(at: batch)
      }
    }
  }

  private func created(_ url: URL) -> Date {
    (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
  }
}
