import CryptoKit
import Darwin
import Foundation

/// One ordered capture. The checkpoint stores settings and small signatures, never scanner rasters.
struct ScanResumePlan: Codable, Equatable, Sendable {
  private enum Kind: String, Codable {
    case strips, merge, combined, infrared

    var mode: PassMode? {
      switch self {
      case .strips: nil
      case .merge: .merge
      case .combined: .combined
      case .infrared: .infrared
      }
    }
  }

  private let version: Int
  private let id: UUID
  private let kind: Kind
  private let mountKey: String
  private let names: [String]
  private let inode: UInt64
  private let device: dev_t
  private struct Publication: Codable, Equatable, Sendable {
    let token: UUID
    let inode: UInt64
  }
  private var publication: Publication?
  var awaitingPublication: Bool { publication != nil }
  var hasReference: Bool { reference != nil }
  private let reference: [Data]?
  let folder: URL
  let format: FilmFormat
  let fullBorder: Bool
  let dpi: Int
  let settings: CalibrationProfile
  let regions: [CGRect]
  private(set) var completed = [Data]()

  var mount: ScanMount {
    if mountKey == ScanMount.holder.areaKey { return .holder }
    return mountKey == ScanMount.anr.areaKey ? .anr : .glass
  }

  var pair: ScanPair? {
    kind.mode.map { ScanPair(folder: folder, mode: $0, fullBorder: fullBorder, id: id) }
  }

  var steps: [ScanPair.Step] {
    pair?.steps(brightness: settings.brightness)
      ?? names.map {
        ScanPair.Step(
          url: folder.appendingPathComponent($0), brightness: settings.brightness, infrared: false)
      }
  }

  var isComplete: Bool { completed.count == steps.count }
  var pendingAreas: [CGRect] {
    if isComplete { return [] }
    return pair != nil ? regions : Array(regions.dropFirst(completed.count))
  }

  @MainActor init(studio: Studio, regions: [CGRect], files: [URL] = [], pair: ScanPair? = nil)
    throws
  {
    guard let first = pair?.first ?? files.first, first.isFileURL,
      (first.host ?? "").isEmpty, first.path.hasPrefix("/"),
      files.allSatisfy({ $0.deletingLastPathComponent() == first.deletingLastPathComponent() })
    else { throw CocoaError(.fileWriteInvalidFileName) }
    let directory = first.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
    guard let source = LibraryStore.SourceID.lookup(directory) else { throw Self.unavailable }
    version = 1
    id = pair?.id ?? UUID()
    kind =
      switch pair?.mode {
      case nil: .strips
      case .merge: .merge
      case .combined: .combined
      case .infrared: .infrared
      }
    folder = directory
    device = source.device
    inode = source.inode
    mountKey = studio.mount.areaKey
    format = studio.filmFormat
    fullBorder = studio.scanFullBorder
    dpi = studio.dpi
    settings = CalibrationProfile(
      focus: studio.calibrationFocus ?? studio.mount.focus, brightness: studio.scanBrightness,
      notch: studio.mount == .holder ? studio.calibrationNotch ?? 2 : nil)
    self.regions = regions
    names = files.map(\.lastPathComponent)
    reference = studio.previewRaster.flatMap {
      Self.samples(in: $0, dpi: studio.boardDPI, regions: regions)
    }
    if pair != nil && !hasReference {
      throw Scanner.Failure(
        tr(
          "Hãy quét xem trước để kiểm tra vị trí phim trước khi quét nhiều lượt.",
          "Scan a preview to check alignment before starting a multi-pass scan."))
    }
    try validate()
  }

  func validate() throws {
    guard version == 1, (1...128).contains(regions.count), mount.areaKey == mountKey,
      format.supports(mount),
      !fullBorder || (mount != .holder && format.is35mm),
      kind.mode?.usesInfrared != true || mount != .glass,
      FilmFormat.resolutions.contains(dpi), (0...254).contains(settings.focus),
      (-2...0).contains(settings.brightness),
      mount == .holder ? (0...4).contains(settings.notch ?? -1) : settings.notch == nil,
      regions.allSatisfy({ ScanArea.fits($0, dpi: dpi, mount: mount) }),
      kind == .strips ? names.count == regions.count : names.isEmpty && regions.count == 1,
      reference.map({ $0.count == regions.count && $0.allSatisfy { $0.count == 256 } }) ?? true
    else { throw CocoaError(.fileReadCorruptFile) }
    guard kind == .strips || hasReference, !awaitingPublication || !completed.isEmpty,
      folder.isFileURL, (folder.host ?? "").isEmpty, folder.path.hasPrefix("/"),
      folder.path == folder.standardizedFileURL.path, folder.query == nil, folder.fragment == nil,
      folder.path.rangeOfCharacter(from: .controlCharacters) == nil,
      Set(names.map { $0.lowercased() }).count == names.count,
      names.allSatisfy(Self.validName), completed.count <= steps.count,
      completed.allSatisfy({ $0.count == SHA256.Digest.byteCount })
    else { throw CocoaError(.fileReadCorruptFile) }
  }

  private static func validName(_ name: String) -> Bool {
    !name.contains("/") && name.rangeOfCharacter(from: .controlCharacters) == nil
      && ["tif", "tiff"].contains((name as NSString).pathExtension.lowercased())
      && name.utf8.count <= 255
  }

  private static var unavailable: Scanner.Failure {
    Scanner.Failure(
      tr(
        "Không tìm thấy đúng thư mục quét. Hãy kết nối lại ổ đĩa hoặc bỏ hàng đợi.",
        "Original scan folder unavailable. Reconnect the drive or forget the queue."))
  }

  func checkFolder() throws {
    guard folder.resolvingSymlinksInPath().path == folder.path,
      LibraryStore.SourceID.lookup(folder) == .init(device: device, inode: inode),
      try folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
    else { throw Self.unavailable }
  }

  func checkFiles() throws {
    try checkFolder()
    for (index, step) in steps.enumerated() {
      try Task.checkCancellation()
      if awaitingPublication && index == completed.count - 1 { continue }
      if index >= completed.count {
        try Self.requireVacant(step.url)
      } else if try Self.digest(step).hash != completed[index] {
        throw Scanner.Failure(
          tr(
            "TIFF đã thay đổi. Khôi phục tệp gốc hoặc bỏ hàng đợi.",
            "A saved TIFF changed. Restore the original or forget the queue.") + " "
            + step.url.lastPathComponent)
      }
    }
  }

  static func requireVacant(_ file: URL) throws {
    var info = stat()
    guard lstat(file.path, &info) != 0, errno == ENOENT else {
      throw Scanner.Failure(
        tr(
          "Không ghi đè tệp có sẵn. Kiểm tra thư mục quét.",
          "Cannot overwrite an existing file. Check the scan folder.") + " "
          + file.lastPathComponent)
    }
  }

  private static func digest(_ step: ScanPair.Step) throws -> (hash: Data, inode: UInt64) {
    let descriptor = Darwin.open(step.url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
    guard descriptor >= 0 else { throw Self.unavailable }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_size > 0, info.st_size <= RasterIO.pixelLimit * 8 + 16 * 1024 * 1024,
      PassProcessor.compatible(step.url, infrared: step.infrared)
    else { throw CocoaError(.fileReadCorruptFile) }
    var hash = SHA256()
    var length = 0
    while let chunk = try handle.read(upToCount: 1_048_576), !chunk.isEmpty {
      try Task.checkCancellation()
      length += chunk.count
      guard length <= info.st_size else { throw CocoaError(.fileReadCorruptFile) }
      hash.update(data: chunk)
    }
    guard length == info.st_size else { throw CocoaError(.fileReadCorruptFile) }
    return (Data(hash.finalize()), info.st_ino)
  }

}

extension ScanResumePlan {
  private static func stagingName(_ token: UUID) -> String {
    "Emulsion-Pending-\(token.uuidString).tif"
  }

  func stagingStep(token: UUID) throws -> ScanPair.Step {
    let plan = steps
    guard completed.count < plan.count, !awaitingPublication else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let next = plan[completed.count]
    return ScanPair.Step(
      url: folder.appendingPathComponent(Self.stagingName(token)),
      brightness: next.brightness, infrared: next.infrared)
  }

  func staged(token: UUID) throws -> Self {
    let source = try stagingStep(token: token)
    let identity = try Self.digest(source)
    var result = self
    result.completed.append(identity.hash)
    result.publication = Publication(token: token, inode: identity.inode)
    return result
  }

  // A digest and inode reach the journal first. After a crash, the same file can be
  // at either side of the rename. A preexisting TIFF with identical bytes is not ours.
  func publish(recovering: Bool = true) throws -> Self {
    guard let publication, let expected = completed.last, completed.count <= steps.count else {
      throw CocoaError(.fileReadCorruptFile)
    }
    try checkFolder()
    let directory = Darwin.open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    guard directory >= 0 else { throw Self.unavailable }
    defer { Darwin.close(directory) }
    var info = stat()
    guard fstat(directory, &info) == 0, info.st_dev == device, info.st_ino == inode else {
      throw Self.unavailable
    }
    let final = steps[completed.count - 1]
    let source = Self.stagingName(publication.token)
    let target = final.url.lastPathComponent
    let pending = fstatat(directory, source, &info, AT_SYMLINK_NOFOLLOW) == 0
    if !pending {
      guard recovering, errno == ENOENT else { throw Self.unavailable }
    }
    let name = pending ? source : target
    if recovering {
      let step = ScanPair.Step(
        url: folder.appendingPathComponent(name),
        brightness: final.brightness, infrared: final.infrared)
      guard try Self.digest(step).hash == expected else { throw CocoaError(.fileReadCorruptFile) }
    }
    guard fstatat(directory, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
      info.st_mode & S_IFMT == S_IFREG, info.st_dev == device, info.st_ino == publication.inode
    else { throw CocoaError(.fileReadCorruptFile) }
    if pending {
      try Self.requireVacant(final.url)
      guard renameatx_np(directory, source, directory, target, UInt32(RENAME_EXCL)) == 0 else {
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
      }
    }
    var result = self
    result.publication = nil
    return result
  }

  func coversPreview(_ raster: Raster, dpi: Int) -> Bool {
    Self.samples(in: raster, dpi: dpi, regions: pendingAreas) != nil
  }

  // This coarse comparison can reject a moved strip. It cannot certify sub-pixel registration.
  func matchesPreview(_ raster: Raster, dpi: Int) -> Bool {
    guard let current = Self.samples(in: raster, dpi: dpi, regions: regions) else { return false }
    guard let reference else { return false }
    let start = pair == nil ? completed.count : 0
    return current.indices.dropFirst(start).allSatisfy { index in
      let delta = zip(current[index], reference[index]).reduce(0) { sum, samples in
        sum + abs(Int(samples.0) - Int(samples.1))
      }
      return delta <= 256 * 10
    }
  }

  private static func samples(in raster: Raster, dpi: Int, regions: [CGRect]) -> [Data]? {
    guard raster.hasValidDimensions, [75, 150].contains(dpi), regions.count <= 128 else {
      return nil
    }
    let scale = Double(dpi) / 25.4
    var samples = [Data]()
    for area in regions {
      guard ScanMount.glass.contains(area) else { return nil }
      var grid = Data()
      for row in 0..<16 {
        for column in 0..<16 {
          let x = Int((area.minX + area.width * (Double(column) + 0.5) / 16) * scale)
          let y = Int((area.minY + area.height * (Double(row) + 0.5) / 16) * scale)
          guard x < raster.width, y < raster.height else { return nil }
          let offset = 3 * (y * raster.width + x)
          let rgb = raster.pixels[offset..<(offset + 3)]
          grid.append(UInt8(rgb.reduce(0) { $0 + Int($1) } / (3 * 256)))
        }
      }
      samples.append(grid)
    }
    return samples
  }
}
