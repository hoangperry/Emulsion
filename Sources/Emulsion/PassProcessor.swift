import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PassMode: Sendable, Hashable {
  case merge, infrared
}

struct PassResult: Sendable {
  let image: Raster
  let mode: PassMode
  let count: Int
  let focus: Int?
  var dx = 0
  var dy = 0
  var inspection: InfraredInspection?

  var summary: String {
    switch mode {
    case .merge:
      let shifts = "Δx \(dx) · Δy \(dy) px"
      let corrected = tr(
        "Mẫu kênh bị cắt ở lần 1 được thay thế", "Clipped channel samples replaced in pass 1")
      return "\(shifts)\n\(corrected) · \(count.formatted())"
    case .infrared:
      return tr("Đã sửa \(count.formatted()) điểm ảnh", "Repaired \(count.formatted()) pixels")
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
  }

  static func load(
    _ first: URL, _ second: URL, mode: PassMode, settings: InfraredSettings = .init()
  ) throws -> LoadedPass {
    try Task.checkCancellation()
    guard first.isFileURL, second.isFileURL,
      first.resolvingSymlinksInPath() != second.resolvingSymlinksInPath()
    else {
      throw Scanner.Failure(tr("Chọn hai tệp TIFF khác nhau.", "Choose two different TIFFs."))
    }
    guard compatible(first), compatible(second, infrared: mode == .infrared) else {
      throw Scanner.Failure(
        tr(
          "Dùng TIFF RGB 16 bit cho ảnh và TIFF xám 8 hoặc 16 bit cho kênh IR. Mỗi tệp chỉ có một ảnh.",
          "Use a 16-bit RGB TIFF for each scan and an 8- or 16-bit grayscale TIFF for IR. One image per file."
        ))
    }
    let a = try RasterIO.read(first)
    let b = try RasterIO.read(second)
    switch mode {
    case .merge: return LoadedPass(original: a, result: try merge(a, b), infrared: nil)
    case .infrared:
      return LoadedPass(
        original: a, result: try clean(a, infrared: b, settings: settings), infrared: b)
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
