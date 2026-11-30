// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import Foundation
import Testing

@testable import FerryMobileCore

@Suite struct FileNameTests {
  @Test(arguments: [
    ("a/b", "a_b"), (" report.txt ", "report.txt"), ("", "file"), (".", "file"), ("..", "file"),
    ("line\nbreak", "line_break"), ("back\\slash", "back_slash"),
  ])
  func cleansNames(input: String, expected: String) {
    #expect(FileNames.clean(input) == expected)
  }

  @Test func uniqueNumbersFromTwoIgnoringCase() {
    var taken = Set<String>()
    #expect(FileNames.unique("Photo.JPG", taken: &taken) == "Photo.JPG")
    #expect(FileNames.unique("photo.jpg", taken: &taken) == "photo (2).jpg")
    #expect(FileNames.unique("photo.jpg", taken: &taken) == "photo (3).jpg")
    #expect(FileNames.unique(".profile", taken: &taken) == ".profile")
    #expect(FileNames.unique(".profile", taken: &taken) == ".profile (2)")
  }

  @Test func availableNumbersFromOne() {
    let existing: Set = ["a.txt", "a (1).txt"]
    #expect(FileNames.available("a.txt") { existing.contains($0) } == "a (2).txt")
    #expect(FileNames.available("b.txt") { existing.contains($0) } == "b.txt")
  }

  @Test func humanBytesMatchesTheApp() {
    #expect(humanBytes(512) == "512 B")
    #expect(humanBytes(1536) == "1.5 KB")
    #expect(humanBytes(25 * 1024 * 1024) == "25 MB")
  }
}

/// A fresh folder for one test, deleted afterwards.
final class Scratch {
  let url: URL
  init() throws {
    url = FileManager.default.temporaryDirectory.appending(path: "ferry-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  }
  deinit { try? FileManager.default.removeItem(at: url) }

  @discardableResult
  func file(_ path: String, _ text: String = "data") throws -> URL {
    let file = url.appending(path: path)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file)
    return file
  }

  func dir(_ path: String) throws -> URL {
    let dir = url.appending(path: path, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }
}

@Suite struct SavingTests {
  @Test func savesIntoFoldersAndNumbersClashes() throws {
    let scratch = try Scratch()
    let documents = try scratch.dir("Documents")
    let file = try scratch.file("incoming/Trip/a.jpg", "jpeg")

    let first = try Saving.save(file: file, relativeDir: "Ferry/Trip/", documents: documents)
    let second = try Saving.save(file: file, relativeDir: "Ferry/Trip/", documents: documents)

    #expect(first.name == "a.jpg")
    #expect(second.name == "a (1).jpg")
    let saved = documents.appending(path: "Ferry/Trip/a (1).jpg")
    #expect(second.uri == saved.absoluteString)
    #expect(try String(contentsOf: saved, encoding: .utf8) == "jpeg")
    // The app's copy stays until Ferry deletes it.
    #expect(FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
  }

  @Test func takesTheNextNameWhenAnotherSaveGetsThereFirst() throws {
    let scratch = try Scratch()
    let documents = try scratch.dir("Documents")
    let file = try scratch.file("incoming/a.jpg", "jpeg")

    let racing = RacingFileManager()
    let saved = try Saving.save(
      file: file, relativeDir: "Ferry/", documents: documents, fileManager: racing)

    #expect(saved.name == "a (1).jpg")
    let folder = documents.appending(path: "Ferry")
    #expect(try String(contentsOf: folder.appending(path: "a.jpg"), encoding: .utf8) == "other")
    #expect(try String(contentsOf: folder.appending(path: "a (1).jpg"), encoding: .utf8) == "jpeg")
  }

  @Test(arguments: ["", "/", "Ferry/../..", "Ferry/./x"])
  func refusesFoldersOutsideDocuments(relativeDir: String) throws {
    let scratch = try Scratch()
    let file = try scratch.file("a.txt")
    #expect(throws: FerryError.self) {
      try Saving.save(file: file, relativeDir: relativeDir, documents: scratch.url)
    }
  }
}

@Suite struct StagingTests {
  @Test func copiesFilesAndFoldersAndCountsEmptyFolders() throws {
    let scratch = try Scratch()
    let picked = try scratch.file("picked/notes.txt", "12345")
    let twin = try scratch.file("other/notes.txt", "abc")
    let folder = try scratch.dir("picked/Trip")
    try scratch.file("picked/Trip/Day 1/a.jpg", "aa")
    try scratch.file("picked/Trip/b.jpg", "bbb")
    let empty = try scratch.dir("picked/Empty")
    let dest = try scratch.dir("outgoing/1")

    var reports: [(Int64, Int64)] = []
    let staged = try Staging(freeSpace: 1 << 40).copy([picked, twin, folder, empty], into: dest) {
      reports.append(($0, $1))
    }

    #expect(staged.skipped == 1)
    #expect(staged.paths.map { URL(filePath: $0).lastPathComponent } == ["notes.txt", "notes (2).txt", "Trip"])
    #expect(FileManager.default.fileExists(atPath: dest.appending(path: "Trip/Day 1/a.jpg").path))
    #expect(reports.first! == (0, 13))
    #expect(reports.last! == (13, 13))
  }

  @Test func refusesWhenThereIsNoRoom() throws {
    let scratch = try Scratch()
    let file = try scratch.file("big.bin", "x")
    let dest = try scratch.dir("out")
    #expect(throws: FerryError.self) {
      try Staging(freeSpace: Staging.spaceMargin).copy([file], into: dest) { _, _ in }
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: dest.path).isEmpty)
  }

  @Test func refusesAnEmptySelection() throws {
    let scratch = try Scratch()
    let empty = try scratch.dir("Empty")
    let dest = try scratch.dir("out")
    #expect(throws: FerryError("There's nothing to share: the selection has no files.")) {
      try Staging(freeSpace: 1 << 40).copy([empty], into: dest) { _, _ in }
    }
  }

  @Test func skipsSymbolicLinksInFolders() throws {
    let scratch = try Scratch()
    let secret = try scratch.file("private/secret.key", "key")
    let folder = try scratch.dir("picked/Folder")
    try scratch.file("picked/Folder/ok.txt")
    try FileManager.default.createSymbolicLink(
      at: folder.appending(path: "link.key"), withDestinationURL: secret)
    let dest = try scratch.dir("out")

    _ = try Staging(freeSpace: 1 << 40).copy([folder], into: dest) { _, _ in }

    let copied = try FileManager.default.contentsOfDirectory(
      atPath: dest.appending(path: "Folder").path)
    #expect(copied == ["ok.txt"])
  }
}

@Suite struct InboxTests {
  @Test func handsOverOnlyCompleteBatchesOnce() throws {
    let scratch = try Scratch()
    let inbox = Inbox(root: scratch.url.appending(path: "Incoming"))
    let done = try inbox.newBatch()
    try Data("a".utf8).write(to: inbox.destination(for: "photo.jpg", in: done))
    try Data("b".utf8).write(to: inbox.destination(for: "photo.jpg", in: done))
    try inbox.complete(done)
    let partial = try inbox.newBatch()
    try Data("c".utf8).write(to: inbox.destination(for: "half.mov", in: partial))

    let batches = inbox.takeBatches()

    #expect(batches.count == 1)
    #expect(batches[0].map(\.lastPathComponent) == ["photo (2).jpg", "photo.jpg"])
    #expect(inbox.takeBatches().isEmpty)
  }

  @Test func discardDeletesTheBatchWithItsLastItem() throws {
    let scratch = try Scratch()
    let inbox = Inbox(root: scratch.url.appending(path: "Incoming"))
    let batch = try inbox.newBatch()
    try Data("a".utf8).write(to: inbox.destination(for: "a.txt", in: batch))
    try Data("b".utf8).write(to: inbox.destination(for: "b.txt", in: batch))
    try inbox.complete(batch)
    let items = try #require(inbox.takeBatches().first)
    #expect(inbox.contains(items[0]))

    inbox.discard(items[0])
    #expect(FileManager.default.fileExists(atPath: items[1].path))
    inbox.discard(items[1])

    #expect(!FileManager.default.fileExists(atPath: items[1].deletingLastPathComponent().path))
    #expect(!inbox.contains(scratch.url.appending(path: "elsewhere.txt")))
  }

  @Test func recoverOffersTakenBatchesAgainAndDropsStaleOnes() throws {
    let scratch = try Scratch()
    let inbox = Inbox(root: scratch.url.appending(path: "Incoming"))
    let batch = try inbox.newBatch()
    try Data("a".utf8).write(to: inbox.destination(for: "a.txt", in: batch))
    try inbox.complete(batch)
    _ = inbox.takeBatches()  // taken, then Ferry closed before sharing it
    let unfinished = try inbox.newBatch()

    inbox.recover(now: .now.addingTimeInterval(2 * 24 * 60 * 60))

    #expect(inbox.takeBatches().count == 1)
    #expect(!FileManager.default.fileExists(atPath: unfinished.path))
  }
}

@Suite struct NotificationTests {
  @Test func onlyPromptsToOpenFerryAreCleared() {
    #expect(FerryShared.asksToOpenFerry(FerryShared.pausedNotificationID))
    #expect(FerryShared.asksToOpenFerry(FerryShared.readyNotificationPrefix + UUID().uuidString))
    // "Download complete", from Tauri's notification plugin.
    #expect(!FerryShared.asksToOpenFerry("1234"))
    #expect(!FerryShared.asksToOpenFerry(UUID().uuidString))
  }
}

@Suite struct URLTests {
  @Test func isInsideIgnoresTrailingSlashesAndLookalikes() {
    let folder = URL(filePath: "/data/Documents", directoryHint: .isDirectory)
    let plain = URL(filePath: "/data/Documents", directoryHint: .notDirectory)
    #expect(URL(filePath: "/data/Documents/Ferry/a.jpg").isInside(folder))
    #expect(URL(filePath: "/data/Documents/Ferry/a.jpg").isInside(plain))
    #expect(!URL(filePath: "/data/DocumentsX/a.jpg").isInside(folder))
    #expect(!URL(filePath: "/data/Documents").isInside(folder))
  }
}

/// Another save takes the name between the check and the first copy.
private final class RacingFileManager: FileManager, @unchecked Sendable {
  private var raced = false

  override func copyItem(at srcURL: URL, to dstURL: URL) throws {
    if !raced {
      raced = true
      try Data("other".utf8).write(to: dstURL)
    }
    try super.copyItem(at: srcURL, to: dstURL)
  }
}
