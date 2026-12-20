import CoreImage
import CryptoKit
import Darwin
import SwiftUI
import UniformTypeIdentifiers

enum CameraImport {
  static let formats: [UTType] = [.rawImage, .tiff, .png, .jpeg, .heic, .heif]

  static func isRaw(_ url: URL) -> Bool {
    UTType(filenameExtension: url.pathExtension)?.conforms(to: .rawImage) == true
  }

  static func digest(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

  // Both the decoder and the library fingerprint use this single bounded snapshot.
  static func snapshot(_ url: URL, byteLimit: Int = 512 * 1024 * 1024) throws -> Data {
    try Task.checkCancellation()
    guard url.isFileURL, (url.host ?? "").isEmpty, !url.path.contains("\0") else {
      throw CocoaError(.fileReadUnsupportedScheme)
    }
    let descriptor = Darwin.open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { Darwin.close(descriptor) }
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_size > 0
    else { throw CocoaError(.fileReadCorruptFile) }
    guard info.st_size <= byteLimit else { throw CocoaError(.fileReadTooLarge) }
    let size = Int(info.st_size)
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: false)
    var bytes = Data(capacity: size)
    while bytes.count < size {
      try Task.checkCancellation()
      let step = min(1024 * 1024, size - bytes.count)
      guard let chunk = try handle.read(upToCount: step), !chunk.isEmpty else {
        throw CocoaError(.fileReadCorruptFile)
      }
      bytes.append(chunk)
    }
    var after = stat()
    guard fstat(descriptor, &after) == 0, after.st_size == info.st_size,
      after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
      after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec
    else { throw CocoaError(.fileReadCorruptFile) }
    return bytes
  }

  static func readRaw(_ url: URL) throws -> (image: Raster, digest: Data) {
    guard isRaw(url) else { throw CocoaError(.fileReadUnknown) }
    let bytes = try snapshot(url)
    try Task.checkCancellation()
    guard let filter = CIRAWFilter(imageData: bytes, identifierHint: nil),
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else {
      throw Scanner.Failure(
        tr("macOS không giải mã được tệp RAW này.", "macOS cannot decode this camera RAW file."))
    }
    filter.isDraftModeEnabled = false
    filter.boostAmount = 0
    filter.localToneMapAmount = 0
    filter.sharpnessAmount = 0
    let size = filter.nativeSize
    guard size.width > 0, size.height > 0,
      size.width * size.height <= CGFloat(RasterIO.pixelLimit),
      let output = filter.outputImage, output.extent.width > 0, output.extent.height > 0,
      output.extent.width * output.extent.height <= CGFloat(RasterIO.pixelLimit),
      let image = CIContext(options: [.cacheIntermediates: false])
        .createCGImage(output, from: output.extent, format: .RGBA16, colorSpace: space)
    else { throw CocoaError(.fileReadCorruptFile) }
    try Task.checkCancellation()
    let raster = try RasterIO.unpack(image, metadata: [kCGImagePropertyProfileName: "sRGB"])
    return (raster, digest(bytes))
  }
}

extension Studio {
  nonisolated static func readStrip(_ url: URL, cameraNegative: Bool, format: FilmFormat) throws
    -> Strip
  {
    let capture = try CameraImport.isRaw(url) ? CameraImport.readRaw(url) : nil
    let image = try capture?.image ?? RasterIO.read(url)
    if capture == nil && !cameraNegative
      && ["jpg", "jpeg", "png", "heic", "heif"].contains(url.pathExtension.lowercased())
    {
      return Strip(
        image: image,
        frames: [Frame(rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))])
    }
    var strip = StripDetector.detect(image, format: format)
    strip.rawFileDigest = capture?.digest
    strip.balance = try FilmBalance.measure(strip)
    return strip
  }

  func openCamera() {
    let picker = NSOpenPanel()
    picker.allowedContentTypes = CameraImport.formats
    picker.prompt = tr("Mở âm bản", "Open Negative")
    picker.message = tr(
      "Ảnh chụp âm bản có nguồn sáng phía sau. Giữ lại viền phim nếu có.",
      "Choose a backlit camera capture of a negative. Include the film edges if visible.")
    let choice = FormatChoice(filmFormat)
    picker.accessoryView = NSHostingView(rootView: ImportFormatPicker(choice: choice))
    picker.isAccessoryViewDisclosed = true
    if picker.runModal() == .OK, let url = picker.url {
      openWhenReady(url, cameraNegative: true, format: choice.value)
    }
  }

  func readFilmEdges(automatic: Bool) {
    edgeTask?.cancel()
    readingEdges = false
    edgeError = nil
    edgeReading = nil
    guard allowEdgeReading, let roll = strip, initialAdjust.negative else { return }
    let version = id
    readingEdges = true
    edgeTask = Task { [weak self] in
      defer { if !Task.isCancelled { self?.readingEdges = false } }
      do {
        let result = try await background { try EdgeReader.read(roll) }
        guard let self, !Task.isCancelled else { return }
        edgeReading = result
        guard automatic, id == version, filmLabel == FilmLabel(), !useFilmNumbers,
          frames.map(\.rect) == roll.frames.map(\.rect),
          let label = result?.automaticLabel(for: frames), label.isValid
        else { return }
        filmLabel = label
      } catch {
        if !Task.isCancelled { self?.edgeError = error.localizedDescription }
      }
    }
  }
}
