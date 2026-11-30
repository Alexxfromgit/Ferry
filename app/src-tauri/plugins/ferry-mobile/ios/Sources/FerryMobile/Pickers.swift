// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
#if os(iOS)
  import FerryMobileCore
  import PhotosUI
  import UIKit
  import UniformTypeIdentifiers

  /// The system pickers for choosing what to send. Picked items are remembered by URI until
  /// they are staged, and only those may be staged: Ferry never reads a path it was merely told.
  @MainActor
  final class Pickers {
    /// Picked items not staged yet, by the URI handed to Rust.
    private var picked: [String: URL] = [:]
    /// Copies the pickers made in temporary storage, deleted once staged.
    private let inbox = URL.temporaryDirectory.appending(path: "Picked", directoryHint: .isDirectory)
    private var delegate: AnyObject?

    nonisolated init() {}

    /// Delete copies left behind when Ferry was closed between picking and sharing.
    func removeLeftovers() {
      try? FileManager.default.removeItem(at: inbox)
    }

    /// Photos and videos, or files: iPhone keeps them apart, so Ferry asks which.
    func pickFiles(from presenter: UIViewController) async throws -> [String] {
      switch await chooseSource(from: presenter) {
      case .photos: return remember(try await pickPhotos(from: presenter))
      case .files: return remember(try await pickDocuments(from: presenter, folder: false))
      case nil: return []
      }
    }

    func pickFolder(from presenter: UIViewController) async throws -> [String] {
      remember(try await pickDocuments(from: presenter, folder: true))
    }

    /// The picked items behind `uris`, which are forgotten.
    func take(_ uris: [String]) throws -> [URL] {
      try uris.map { uri in
        guard let url = picked.removeValue(forKey: uri) else {
          throw FerryError("Ferry can only share files picked in Ferry.")
        }
        return url
      }
    }

    /// Delete the temporary copies among `urls` once they are staged (or staging failed).
    func discard(_ urls: [URL]) {
      for url in urls {
        if url.isInside(inbox) {
          // One folder per photo, so names never clash.
          try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        } else if url.isInside(.temporaryDirectory) {
          // The document picker's own copy.
          try? FileManager.default.removeItem(at: url)
        } else if let inbox = Inbox.shared, inbox.contains(url) {
          // Shared to Ferry from another app's share sheet.
          inbox.discard(url)
        }
      }
    }

    /// Hand `urls` out as URIs that [take] accepts: picked here, or shared to Ferry.
    func remember(_ urls: [URL]) -> [String] {
      urls.map { url in
        let uri = url.absoluteString
        picked[uri] = url
        return uri
      }
    }

    // ------------------------------------------------------------ the choice

    private enum Source { case photos, files }

    private func chooseSource(from presenter: UIViewController) async -> Source? {
      await withCheckedContinuation { (done: CheckedContinuation<Source?, Never>) in
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "Photos & Videos", style: .default) { _ in done.resume(returning: .photos) })
        sheet.addAction(UIAlertAction(title: "Files", style: .default) { _ in done.resume(returning: .files) })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: nil) })
        presenter.present(sheet, animated: true)
      }
    }

    // ---------------------------------------------------------------- photos

    private func pickPhotos(from presenter: UIViewController) async throws -> [URL] {
      var config = PHPickerConfiguration()
      config.selectionLimit = 0
      config.selection = .ordered
      // The original (HEIC, HEVC…), not a compatible copy: the recipient gets the real file.
      config.preferredAssetRepresentationMode = .current
      let picker = PHPickerViewController(configuration: config)
      // The results only go from the picker's delegate, on the main thread, to this function.
      let results = await withCheckedContinuation { (done: CheckedContinuation<Unchecked<[PHPickerResult]>, Never>) in
        let delegate = PhotoDelegate { results in done.resume(returning: Unchecked(results)) }
        self.delegate = delegate
        picker.delegate = delegate
        presenter.present(picker, animated: true)
      }
      delegate = nil
      var urls: [URL] = []
      do {
        for result in results.value {
          urls.append(try await copy(result.itemProvider))
        }
      } catch {
        // Nothing is shared then: the copies made so far go.
        discard(urls)
        throw error
      }
      return urls
    }

    /// Copy a picked photo or video into the inbox: the system's file only lasts as long as
    /// its callback.
    private func copy(_ provider: NSItemProvider) async throws -> URL {
      let types = provider.registeredContentTypes
      guard
        let type = types.first(where: { $0.conforms(to: .movie) || $0.conforms(to: .image) })
          ?? types.first
      else {
        throw FerryError("Couldn't read a picked item.")
      }
      let folder = inbox.appending(path: UUID().uuidString, directoryHint: .isDirectory)
      let suggested = provider.suggestedName
      return try await withCheckedThrowingContinuation { done in
        _ = provider.loadFileRepresentation(for: type, openInPlace: false) { url, _, error in
          guard let url else {
            done.resume(throwing: FerryError("Couldn't read a picked item: \(error?.localizedDescription ?? "unknown error")"))
            return
          }
          let ext = url.pathExtension.isEmpty ? (type.preferredFilenameExtension ?? "") : url.pathExtension
          let base = suggested.map { ext.isEmpty || $0.lowercased().hasSuffix(".\(ext.lowercased())") ? $0 : "\($0).\(ext)" }
          let target = folder.appending(path: FileNames.clean(base ?? url.lastPathComponent))
          do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: target)
            done.resume(returning: target)
          } catch {
            done.resume(throwing: FerryError("Couldn't copy a picked item: \(error.localizedDescription)"))
          }
        }
      }
    }

    // ----------------------------------------------------------------- files

    private func pickDocuments(from presenter: UIViewController, folder: Bool) async throws -> [URL] {
      // Files are copied by the system into Ferry's temporary storage; a folder can't be, so
      // it is read in place with the access the picker grants.
      let picker =
        folder
        ? UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        : UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
      picker.allowsMultipleSelection = !folder
      let urls = await withCheckedContinuation { (done: CheckedContinuation<[URL], Never>) in
        let delegate = DocumentDelegate { urls in done.resume(returning: urls) }
        self.delegate = delegate
        picker.delegate = delegate
        presenter.present(picker, animated: true)
      }
      delegate = nil
      return urls
    }
  }

  private final class PhotoDelegate: NSObject, PHPickerViewControllerDelegate {
    private var finish: (([PHPickerResult]) -> Void)?
    init(_ finish: @escaping ([PHPickerResult]) -> Void) { self.finish = finish }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
      picker.dismiss(animated: true)
      finish?(results)
      finish = nil
    }
  }

  private final class DocumentDelegate: NSObject, UIDocumentPickerDelegate {
    private var finish: (([URL]) -> Void)?
    init(_ finish: @escaping ([URL]) -> Void) { self.finish = finish }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
      finish?(urls)
      finish = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
      finish?([])
      finish = nil
    }
  }
#endif
