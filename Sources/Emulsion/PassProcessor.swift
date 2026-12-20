import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PassMode: Sendable, Hashable {
  case merge, infrared, combined

  var usesInfrared: Bool { self != .merge }
  var mergesRGB: Bool { self != .infrared }

  var suffix: String {
    switch self {
    case .merge: "-Merged.tif"
    case .infrared: "-IR.tif"
    case .combined: "-Merged-IR.tif"
    }
  }
}

struct PassResult: Sendable {
  let image: Raster
  let mode: PassMode
  let count: Int
  let focus: Int?
  var dx = 0
  var dy = 0
  var inspection: InfraredInspection?
  var recovered = 0

  var canSave: Bool { mode != .infrared || count > 0 }

  var summary: String {
    switch mode {
    case .merge:
      let shifts = "Δx \(dx) · Δy \(dy) px"
      let corrected = tr(
        "Mẫu kênh bị cắt ở lần 1 được thay thế", "Clipped channel samples replaced in pass 1")
      return "\(shifts)\n\(corrected) · \(count.formatted())"
    case .infrared:
      return tr("Đã sửa \(count.formatted()) điểm ảnh", "Repaired \(count.formatted()) pixels")
    case .combined:
      let shift = "RGB  Δx \(dx)  Δy \(dy) px"
      let repaired = tr("Điểm ảnh sửa bằng IR", "Pixels repaired by IR")
      let restored = tr("Mẫu kênh hết bão hòa", "Clipped samples replaced")
      return "\(shift)\n\(restored) · \(recovered.formatted())\n\(repaired) · \(count.formatted())"
    }
  }
}

enum PassProcessor {
  static func process(
    _ first: URL, _ second: URL, mode: PassMode = .merge, settings: InfraredSettings = .init()
  ) throws -> PassResult {
    try load(first, second, mode: mode, settings: settings).result
  }

  struct LoadedPass: Sendable {
    let original: Raster
    let result: PassResult
    let infrared: Raster?
    var merged: Raster?
  }

  private static func distinctFiles(_ files: [URL]) -> Bool {
    let resolved = files.map { $0.resolvingSymlinksInPath().standardizedFileURL }
    guard Set(resolved).count == files.count else { return false }
    let ids = resolved.compactMap {
      try? $0.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
    }
    return ids.enumerated().allSatisfy { index, value in
      !ids.prefix(index).contains { $0.isEqual(value) }
    }
  }

  static func load(
    _ first: URL, _ second: URL, mode: PassMode, settings: InfraredSettings = .init(),
    infrared: URL? = nil
  ) throws -> LoadedPass {
    try Task.checkCancellation()
    let files = [first, second] + (infrared.map { [$0] } ?? [])
    guard files.count == (mode == .combined ? 3 : 2), files.allSatisfy(\.isFileURL),
      distinctFiles(files)
    else {
      throw Scanner.Failure(tr("Chọn các tệp TIFF khác nhau.", "Choose distinct TIFF files."))
    }
    guard compatible(first), compatible(second, infrared: mode == .infrared),
      infrared.map({ compatible($0, infrared: true) }) ?? true
    else {
      throw Scanner.Failure(
        tr(
          "Dùng TIFF RGB 16 bit cho ảnh và TIFF xám 8 hoặc 16 bit cho kênh IR. Mỗi tệp chỉ có một ảnh.",
          "Use a 16-bit RGB TIFF for each scan and an 8- or 16-bit grayscale TIFF for IR. One image per file."
        ))
    }
    let a = try RasterIO.read(first)
    switch mode {
    case .merge:
      return LoadedPass(original: a, result: try merge(a, RasterIO.read(second)), infrared: nil)
    case .infrared:
      let b = try RasterIO.read(second)
      return LoadedPass(
        original: a, result: try clean(a, infrared: b, settings: settings), infrared: b)
    case .combined:
      guard let infrared else { throw CocoaError(.fileReadNoSuchFile) }
      // The second RGB raster can be released before reading the IR channel.
      let merged = try merge(a, RasterIO.read(second))
      let channel = try RasterIO.read(infrared)
      let cleaned = try clean(merged.image, infrared: channel, settings: settings)
      let result = PassResult(
        image: cleaned.image, mode: .combined, count: cleaned.count,
        focus: cleaned.focus ?? merged.focus, dx: merged.dx, dy: merged.dy,
        inspection: cleaned.inspection, recovered: merged.count)
      return LoadedPass(original: a, result: result, infrared: channel, merged: merged.image)
    }
  }

  static func compatible(_ url: URL, infrared: Bool = false) -> Bool {
    guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetType(source) as String? == UTType.tiff.identifier,
      CGImageSourceGetCount(source) == 1,
      let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      info[kCGImagePropertyHasAlpha] as? Bool != true,
      info[kCGImagePropertyIsFloat] as? Bool != true,
      let depth = info[kCGImagePropertyDepth] as? Int,
      let model = info[kCGImagePropertyColorModel] as? String
    else { return false }
    if infrared {
      return (depth == 8 || depth == 16) && model == kCGImagePropertyColorModelGray as String
    }
    return depth == 16 && model == kCGImagePropertyColorModelRGB as String
  }

  static func checkGeometry(_ a: Raster, _ b: Raster) throws {
    try Task.checkCancellation()
    guard a.hasValidDimensions, b.hasValidDimensions, a.width == b.width, a.height == b.height,
      a.width <= RasterIO.pixelLimit / a.height,
      a.pixels.count == a.width * a.height * 3, a.pixels.count == b.pixels.count,
      min(a.width, a.height) >= 24
    else {
      throw Scanner.Failure(
        tr(
          "Hai ảnh cần cùng kích thước và mỗi cạnh ít nhất 24 px.",
          "Images must have identical dimensions, at least 24 px on each side."))
    }
    if let first = a.dpi, let second = b.dpi,
      abs(first.x - second.x) > 0.5 || abs(first.y - second.y) > 0.5
    {
      throw Scanner.Failure(tr("Độ phân giải hai ảnh khác nhau.", "The scan resolutions differ."))
    }
  }
}
