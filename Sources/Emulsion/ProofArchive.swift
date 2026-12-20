import CoreGraphics
import CryptoKit
import Darwin
import Foundation

/// One local 35 mm assembly. The file contains a bounded JSON header, packed RGB16
/// thumbnails in strip order, then a checksum of the header and image bytes.
struct ProofArchive: Sendable {
  struct Saved: Sendable {
    let roll: ProofRoll
    let title: String
  }

  enum Problem: LocalizedError {
    case damaged, changed

    var errorDescription: String? {
      switch self {
      case .damaged:
        tr("Không đọc được cuộn ghép đã lưu.", "The saved proof roll is damaged or unsupported.")
      case .changed:
        tr(
          "Cuộn ghép đã thay đổi. Hãy mở lại bảng ảnh.",
          "The proof roll changed. Reopen Contact Sheet.")
      }
    }
  }

  private static let headerLimit = 256 * 1024
  private static let byteLimit = 80 * 1024 * 1024
  private let folder: URL
  let file: URL
  var exists: Bool { FileManager.default.fileExists(atPath: file.path) }

  init(folder: URL = URL.applicationSupportDirectory.appending(path: "Emulsion")) {
    self.folder = folder
    file = folder.appending(path: "ProofRoll")
  }

  func read() throws -> Saved? {
    guard let directory = try openFolder() else { return nil }
    defer { Darwin.close(directory) }
    return try read(in: directory)
  }

  func write(_ roll: ProofRoll, title: String, replacing previous: ProofRoll) throws {
    guard folder.isFileURL, !folder.path.contains("\0") else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try withLock { directory in
      let expected = previous.isEmpty ? nil : previous.revision
      guard try read(in: directory)?.roll.revision == expected else { throw Problem.changed }
      try Task.checkCancellation()
      guard !roll.isEmpty else {
        if expected != nil { try remove(in: directory) }
        return
      }
      let header = Header(roll: roll, title: title)
      try header.validate()
      let data = try JSONEncoder().encode(header)
      guard data.count <= Self.headerLimit else { throw CocoaError(.fileWriteOutOfSpace) }
      try replace(roll, metadata: data, in: directory)
    }
  }

  func discardDamaged() throws {
    try withLock { directory in
      do { _ = try read(in: directory) } catch Problem.damaged {
        try remove(in: directory)
        return
      }
      throw Problem.changed
    }
  }

  private func openFolder() throws -> Int32? {
    guard folder.isFileURL, !folder.path.contains("\0") else {
      throw CocoaError(.fileReadInvalidFileName)
    }
    let descriptor = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
    if descriptor < 0 && errno == ENOENT { return nil }
    guard descriptor >= 0 else { throw systemError }
    return descriptor
  }

  private var systemError: POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }

  private func withLock(_ work: (Int32) throws -> Void) throws {
    guard let directory = try openFolder() else { throw CocoaError(.fileNoSuchFile) }
    defer { Darwin.close(directory) }
    guard flock(directory, LOCK_EX | LOCK_NB) == 0 else { throw systemError }
    try work(directory)
  }

  private func remove(in directory: Int32) throws {
    guard unlinkat(directory, file.lastPathComponent, 0) == 0 else { throw systemError }
  }

  private func read(in directory: Int32) throws -> Saved? {
    let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
    let descriptor = Darwin.openat(directory, file.lastPathComponent, flags)
    if descriptor < 0 && errno == ENOENT { return nil }
    guard descriptor >= 0 else { throw systemError }
    defer { Darwin.close(descriptor) }
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
      throw CocoaError(.fileReadUnknown)
    }
    guard info.st_size <= Self.byteLimit else { throw Problem.damaged }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
    let prefix = try handle.exactly(4)
    let count = prefix.reduce(0) { ($0 << 8) | Int($1) }
    guard (1...Self.headerLimit).contains(count) else { throw Problem.damaged }
    let metadata = try handle.exactly(count)
    let header: Header
    do { header = try JSONDecoder().decode(Header.self, from: metadata) } catch is DecodingError {
      throw Problem.damaged
    }
    try header.validate()
    var hash = SHA256()
    hash.update(data: metadata)
    let roll = try header.restore { size in
      try Task.checkCancellation()
      let bytes = try handle.exactly(size)
      hash.update(data: bytes)
      return bytes
    }
    guard try handle.exactly(SHA256.Digest.byteCount) == Data(hash.finalize()),
      try handle.offset() == info.st_size
    else { throw Problem.damaged }
    return Saved(roll: roll, title: header.title)
  }

  private func replace(_ roll: ProofRoll, metadata: Data, in directory: Int32) throws {
    let temporary = ".ProofRoll-" + UUID().uuidString
    let flags = O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW
    let descriptor = Darwin.openat(directory, temporary, flags, 0o600)
    guard descriptor >= 0 else { throw systemError }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    do {
      let prefix = withUnsafeBytes(of: UInt32(metadata.count).bigEndian) { Data($0) }
      try handle.write(contentsOf: prefix)
      try handle.write(contentsOf: metadata)
      var hash = SHA256()
      hash.update(data: metadata)
      for tile in roll.entries.flatMap({ $0.proof.tiles }) {
        try Task.checkCancellation()
        let image = tile.image
        guard image.bitsPerComponent == 16, image.bitsPerPixel == 48,
          image.bytesPerRow == image.width * 6, let pixels = image.dataProvider?.data,
          CFDataGetLength(pixels) == image.bytesPerRow * image.height
        else { throw CocoaError(.fileWriteUnknown) }
        hash.update(data: pixels as Data)
        try handle.write(contentsOf: pixels as Data)
      }
      try handle.write(contentsOf: Data(hash.finalize()))
      try handle.synchronize()
      try handle.close()
      try Task.checkCancellation()
      guard renameat(directory, temporary, directory, file.lastPathComponent) == 0 else {
        throw systemError
      }
    } catch {
      unlinkat(directory, temporary, 0)
      throw error
    }
  }
}

extension FileHandle {
  fileprivate func exactly(_ count: Int) throws -> Data {
    guard let bytes = try read(upToCount: count), bytes.count == count else {
      throw ProofArchive.Problem.damaged
    }
    return bytes
  }
}

extension Studio {
  func restoreProofRoll() async throws {
    let archive = proofArchive
    let saved = try await background { try archive.read() }
    try Task.checkCancellation()
    proofRoll = saved?.roll ?? ProofRoll()
    proofTitle = saved?.title ?? ""
  }

  func saveProofRoll(_ roll: ProofRoll, title: String, damaged: Bool = false) async throws {
    let previous = proofRoll
    let archive = proofArchive
    try await background {
      if damaged {
        try archive.discardDamaged()
      } else {
        try archive.write(roll, title: title, replacing: previous)
      }
    }
    proofRoll = roll
    proofTitle = title
  }
}
