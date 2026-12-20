import CryptoKit
import Darwin
import Foundation

private struct RasterFingerprint: Codable, Equatable, Sendable {
  let version: Int
  let sha256: Data

  var isValid: Bool { (1...2).contains(version) && sha256.count == SHA256.Digest.byteCount }

  // Version 2 identifies the original RAW bytes. Core Image may change its rendering across OS updates.
  static func measure(_ strip: Strip) async throws -> Self {
    if let digest = strip.rawFileDigest {
      return Self(version: 2, sha256: digest)
    }
    return try await measure(strip.image)
  }

  // Version 1 covers all interleaved RGB16 samples, little-endian on both supported Macs.
  // Recipe validation checks the dimensions. Changes to metadata alone are harmless.
  static func measure(_ image: Raster) async throws -> Self {
    try await background {
      guard image.hasValidDimensions, image.pixels.count == image.width * image.height * 3
      else { throw CocoaError(.fileReadCorruptFile) }
      let chunkSize = 1024 * 1024
      var hash = SHA256()
      try image.pixels.withUnsafeBytes { bytes in
        for start in stride(from: 0, to: bytes.count, by: chunkSize) {
          try Task.checkCancellation()
          let chunk = bytes[start..<min(start + chunkSize, bytes.count)]
          hash.update(bufferPointer: UnsafeRawBufferPointer(rebasing: chunk))
        }
      }
      return Self(version: 1, sha256: Data(hash.finalize()))
    }
  }
}

/// References one original. Recipe data contains crops and adjustments, never preview pixels.
struct LibraryStrip: Codable, Equatable, Identifiable, Sendable {
  let source: URL
  let cameraNegative: Bool
  let allowEdgeReading: Bool
  let index: Int
  let useFilmNumbers: Bool
  let format: FilmFormat?
  let count: Int
  private let recipe: Data
  private let fingerprint: RasterFingerprint?

  var id: URL { source }

  @MainActor init(_ studio: Studio) async throws {
    guard let url = studio.source, let strip = studio.strip else {
      throw Scanner.Failure(
        tr("Mở ảnh trước khi lưu dải phim.", "Open an image before saving a strip."))
    }
    source = url.standardizedFileURL
    cameraNegative = studio.cameraNegative
    allowEdgeReading = studio.allowEdgeReading
    index = studio.index
    useFilmNumbers = studio.useFilmNumbers
    format = studio.installedFormat
    count = studio.frames.count
    recipe = try Recipe.encode(
      strip.image, studio.frames, studio.edits, studio.included, filmLabel: studio.filmLabel,
      format: format)
    fingerprint = try await RasterFingerprint.measure(strip)
    try Task.checkCancellation()
    _ = try validatedRecipe(for: strip.image)
  }

  fileprivate var isValid: Bool {
    source.isFileURL && (source.host ?? "").isEmpty && source.path.hasPrefix("/")
      && !source.path.contains("\0") && (1...64).contains(count) && (0..<count).contains(index)
      && !recipe.isEmpty && recipe.count <= 256 * 1024 && fingerprint?.isValid != false
  }

  func decoded(for strip: Strip) async throws -> Recipe {
    let value = try validatedRecipe(for: strip.image)
    guard let fingerprint else {
      throw Scanner.Failure(
        tr(
          "Chưa thể xác minh ảnh của dải phim cũ này. Hãy mở ảnh gốc và cập nhật dải phim.",
          "This older strip has no image fingerprint. Open the original and update the strip."))
    }
    let current =
      try await fingerprint.version == 1
      ? RasterFingerprint.measure(strip.image) : RasterFingerprint.measure(strip)
    guard current == fingerprint else {
      throw Scanner.Failure(
        tr(
          "Ảnh gốc đã thay đổi. Hãy khôi phục ảnh đã lưu trước khi mở lại dải phim.",
          "The original image has changed. Restore the original before reopening this strip."))
    }
    return value
  }

  private func validatedRecipe(for image: Raster) throws -> Recipe {
    let value = try Recipe.decode(recipe, for: image)
    guard isValid, value.areas.count == count, value.format == format else {
      throw CocoaError(.fileReadCorruptFile)
    }
    if useFilmNumbers {
      guard let label = value.filmLabel,
        value.areas.indices.allSatisfy({
          (0...99).contains(label.exportNumber(at: $0, count: count))
        })
      else {
        throw Scanner.Failure(
          tr("Số khung phim phải nằm trong khoảng 00–99.", "Film numbers must be 00–99."))
      }
    }
    return value
  }

  @MainActor func reopen(in studio: Studio) async throws {
    let url = source
    try await background {
      guard isValid, (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
      else {
        throw Scanner.Failure(
          tr(
            "Không tìm thấy ảnh gốc. Đặt ảnh về đường dẫn sau hoặc kết nối lại ổ đĩa.",
            "Original unavailable. Restore it to this path or reconnect the drive.") + "\n"
            + url.path)
      }
    }
    try Task.checkCancellation()
    try await studio.install(
      source, cameraNegative: cameraNegative, restoring: self, allowEdgeReading: allowEdgeReading)
  }
}

struct LibraryRoll: Codable, Equatable, Identifiable, Sendable {
  var id = UUID()
  var name: String
  var stock = ""
  var date = ""
  var camera = ""
  var lens = ""
  var iso = ""
  var lab = ""
  var strips: [LibraryStrip] = []
  var lockedBalance: RollBalance?

  var validDate: Bool {
    if date.isEmpty { return true }
    let format = Date.ISO8601FormatStyle().year().month().day()
    guard let parsed = try? format.parse(date) else { return false }
    return format.format(parsed) == date
  }

  var validISO: Bool {
    iso.isEmpty
      || (iso.utf8.count <= 7 && iso.utf8.allSatisfy { (48...57).contains($0) }
        && (Int(iso) ?? 0) > 0)
  }

  var validFields: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && validDate && validISO
      && (lockedBalance?.isValid ?? true)
      && [name, stock, camera, lens, lab].allSatisfy {
        $0.count <= 80 && $0.rangeOfCharacter(from: .newlines.union(.controlCharacters)) == nil
      }
  }

  func matches(_ text: String) -> Bool {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return query.isEmpty
      || [name, stock, date, camera, lens, iso, lab].contains {
        $0.localizedStandardContains(query)
      } || strips.contains { $0.source.lastPathComponent.localizedStandardContains(query) }
  }

  mutating func save(_ strip: LibraryStrip) {
    if let index = strips.firstIndex(where: { $0.source == strip.source }) {
      strips[index] = strip
    } else {
      strips.append(strip)
    }
  }
}

struct LibraryStore: Sendable {
  struct SourceID: Hashable, Sendable {
    let device: dev_t
    let inode: ino_t

    static func lookup(_ file: URL) -> Self? {
      var info = stat()
      guard fstatat(AT_FDCWD, file.path, &info, 0) == 0 else { return nil }
      return Self(device: info.st_dev, inode: info.st_ino)
    }
  }

  private struct Catalog: Codable {
    let version: Int
    let rolls: [LibraryRoll]

    func validate() throws {
      guard version == 1, Set(rolls.map(\.id)).count == rolls.count,
        rolls.allSatisfy({ roll in
          roll.validFields && Set(roll.strips.map(\.id)).count == roll.strips.count
            && roll.strips.allSatisfy(\.isValid)
        })
      else { throw CocoaError(.fileReadCorruptFile) }
    }

    func checkUniqueSources() throws {
      var paths = Set<String>()
      var resources = Set<SourceID>()
      for strip in rolls.flatMap(\.strips) {
        try Task.checkCancellation()
        let url = strip.source.standardizedFileURL.resolvingSymlinksInPath()
        // Disconnected originals can still be checked by path.
        let unique = SourceID.lookup(url).map { resources.insert($0).inserted } ?? true
        guard unique, paths.insert(url.path).inserted else {
          throw Scanner.Failure(
            tr(
              "Dải phim đã thuộc một cuộn khác. Hãy gỡ dải khỏi cuộn đó trước.",
              "This strip belongs to another roll. Remove it from that roll first."))
        }
      }
    }
  }

  private static let byteLimit = 32 * 1024 * 1024
  private let folder: URL
  let file: URL

  init(folder: URL = URL.applicationSupportDirectory.appending(path: "Emulsion")) {
    self.folder = folder
    file = folder.appendingPathComponent("FilmLibrary.plist")
  }

  func read() throws -> [LibraryRoll] {
    guard let directory = try openFolder() else { return [] }
    defer { Darwin.close(directory) }
    return try read(in: directory)
  }

  private func openFolder() throws -> Int32? {
    guard folder.isFileURL, !folder.path.contains("\0") else {
      throw CocoaError(.fileReadInvalidFileName)
    }
    let directory = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    if directory < 0, errno == ENOENT { return nil }
    guard directory >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    return directory
  }

  private func read(in directory: Int32) throws -> [LibraryRoll] {
    let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK
    let descriptor = Darwin.openat(directory, file.lastPathComponent, flags)
    if descriptor < 0, errno == ENOENT { return [] }
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { Darwin.close(descriptor) }
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
    let data = try handle.read(upToCount: Self.byteLimit + 1) ?? Data()
    guard data.count <= Self.byteLimit else { throw CocoaError(.fileReadTooLarge) }
    let catalog = try PropertyListDecoder().decode(Catalog.self, from: data)
    try catalog.validate()
    return catalog.rolls
  }

  func write(_ rolls: [LibraryRoll], replacing previous: [LibraryRoll]) throws {
    let next = Catalog(version: 1, rolls: rolls)
    try next.validate()
    try next.checkUniqueSources()
    let data = try PropertyListEncoder().encode(next)
    guard data.count <= Self.byteLimit else { throw CocoaError(.fileWriteOutOfSpace) }
    try Task.checkCancellation()
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    guard let directory = try openFolder() else { throw CocoaError(.fileNoSuchFile) }
    defer { Darwin.close(directory) }
    // The directory stays locked across the rename that replaces the catalog inode.
    guard flock(directory, LOCK_EX | LOCK_NB) == 0 else {
      guard errno == EWOULDBLOCK else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
      throw Scanner.Failure(
        tr(
          "Thư viện đang được lưu ở cửa sổ khác. Hãy thử lại.",
          "Another window is saving the library. Try again."))
    }
    guard try read(in: directory) == previous else {
      throw Scanner.Failure(
        tr(
          "Thư viện đã thay đổi. Hãy đóng rồi mở lại thư viện.",
          "The library changed. Close and reopen it before saving."))
    }
    try replace(with: data, in: directory)
  }

  private func replace(with data: Data, in directory: Int32) throws {
    let temporary = ".FilmLibrary-" + UUID().uuidString
    let flags = O_WRONLY | O_CLOEXEC | O_CREAT | O_EXCL | O_NOFOLLOW
    let descriptor = Darwin.openat(directory, temporary, flags, 0o600)
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    do {
      try handle.write(contentsOf: data)
      try handle.close()
      try Task.checkCancellation()
      guard renameat(directory, temporary, directory, file.lastPathComponent) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
    } catch {
      unlinkat(directory, temporary, 0)
      throw error
    }
  }
}
