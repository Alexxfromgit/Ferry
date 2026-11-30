// SPDX-License-Identifier: GPL-3.0-only
// Copyright © 2026 Oleksandr Rubtsov. Additional terms under GPL-3.0 section 7 apply; see NOTICE.md.
import Foundation

/// File names as Ferry writes them, matching the Android side (`Staging.kt`).
public enum FileNames {
  /// A name that is safe as one path component: no separators or control characters, and
  /// never empty, `.` or `..`.
  public static func clean(_ name: String) -> String {
    let mapped = String(
      String.UnicodeScalarView(
        name.unicodeScalars.map { scalar in
          scalar == "/" || scalar == "\\" || scalar.value < 32 ? "_" : scalar
        }))
    let cleaned = mapped.trimmingCharacters(in: .whitespacesAndNewlines)
    switch cleaned {
    case "", ".", "..": return "file"
    default: return cleaned
    }
  }

  /// `name`, or `name (2)`, `name (3)`… (before the extension), whichever isn't in `taken` yet,
  /// ignoring case. The result is added to `taken`.
  public static func unique(_ name: String, taken: inout Set<String>) -> String {
    var candidate = name
    var n = 2
    while !taken.insert(candidate.lowercased()).inserted {
      candidate = numbered(name, n)
      n += 1
    }
    return candidate
  }

  /// `name`, or `name (1)`, `name (2)`… (before the extension), whichever `exists` says is free.
  /// Saved files are numbered from 1, the way Android numbers files in Downloads.
  public static func available(_ name: String, exists: (String) -> Bool) -> String {
    var candidate = name
    var n = 1
    while exists(candidate) {
      candidate = numbered(name, n)
      n += 1
    }
    return candidate
  }

  /// `report.pdf` → `report (n).pdf`; a leading dot isn't an extension (`.profile (n)`).
  static func numbered(_ name: String, _ n: Int) -> String {
    let dot = name.lastIndex(of: ".").flatMap { $0 > name.startIndex ? $0 : nil } ?? name.endIndex
    return "\(name[..<dot]) (\(n))\(name[dot...])"
  }
}

/// Sizes written the way the app writes them (`bytes` in `app/src/lib/format.ts`).
public func humanBytes(_ bytes: Int64) -> String {
  let units = ["B", "KB", "MB", "GB", "TB"]
  var value = Double(bytes)
  var unit = 0
  while value >= 1024, unit < units.count - 1 {
    value /= 1024
    unit += 1
  }
  if unit == 0 { return "\(bytes) B" }
  let digits = value < 10 ? "%.1f %@" : "%.0f %@"
  return String(format: digits, locale: Locale(identifier: "en_US_POSIX"), value, units[unit])
}

extension URL {
  /// Whether this file URL is somewhere below the folder `folder`.
  public func isInside(_ folder: URL) -> Bool {
    // A folder's path may or may not end in "/", depending on how its URL was made.
    var prefix = folder.standardizedFileURL.path(percentEncoded: false)
    if !prefix.hasSuffix("/") { prefix += "/" }
    return standardizedFileURL.path(percentEncoded: false).hasPrefix(prefix)
  }
}

/// A failure with a message for the user.
public struct FerryError: LocalizedError, Equatable {
  public let message: String
  public init(_ message: String) { self.message = message }
  public var errorDescription: String? { message }
}
