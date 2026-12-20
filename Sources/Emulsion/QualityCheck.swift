import CoreGraphics
import Foundation

struct QualitySummary: Sendable {
  enum Focus { case inconclusive, soft, defined }
  enum Side: CaseIterable { case top, right, bottom, left }
  struct Edge: Sendable {
    let side: Side
    let yellow: Bool
    let depth: Int

    func region(_ size: CGSize) -> CGRect {
      let extent = CGFloat(depth)
      switch side {
      case .top: return CGRect(x: 0, y: 0, width: size.width, height: extent)
      case .left: return CGRect(x: 0, y: 0, width: extent, height: size.height)
      case .bottom:
        return CGRect(x: 0, y: size.height - extent, width: size.width, height: extent)
      case .right:
        return CGRect(x: size.width - extent, y: 0, width: extent, height: size.height)
      }
    }
  }

  let spots: [CGPoint]
  let focus: Focus
  let edges: [Edge]
  let partial: Bool
  let clippedLow: Int
  let clippedHigh: Int
  let count: Int
  let reduced: Bool
  var clipping: Bool { max(clippedLow, clippedHigh) * 100 >= count }
  var framing: Bool { partial || !edges.isEmpty }
}

struct QualityCheck: Sendable {
  let image: CGImage?
  let mask: CGImage?
  let summary: QualitySummary

  static func inspect(_ strip: Strip, frame: Frame, edit: Adjust, preview: Bool) throws -> Self {
    try Task.checkCancellation()
    guard edit.isValid else { throw CocoaError(.fileReadCorruptFile) }
    let geometry = FilmBorder(strip, frame: frame, edit: edit)
    let rect = geometry.sample
    let reduced = rect.width * rect.height > 32_000_000
    var base = edit
    base.fullBorder = nil
    base.sharpness = 0
    base.dust = false
    let source =
      geometry.isolateBalance
      ? Strip(image: strip.image, frames: [Frame(rect: rect)]) : strip
    let raw = try ColorEngine.render(
      source, frame: Frame(rect: rect), adjust: base, maxSide: reduced ? 4096 : 0)
    let spots = try dust(raw)
    let focus = try detail(raw)
    let scale = reduced ? 4096 / max(rect.width, rect.height) : 1
    var pixels = raw.pixels
    try ColorEngine.finish(
      &pixels, width: raw.width, height: raw.height, scale: scale, adjust: edit)
    let developed = Raster(width: raw.width, height: raw.height, pixels: pixels)
    let limits = try clipped(developed, overlay: preview)
    let edges = try QualitySummary.Side.allCases.compactMap {
      try border(developed, side: $0)
    }
    let summary = QualitySummary(
      spots: spots, focus: focus, edges: edges, partial: frame.partial, clippedLow: limits.low,
      clippedHigh: limits.high, count: raw.width * raw.height, reduced: reduced)
    return Self(
      image: preview ? try RasterIO.cgImage(developed) : nil, mask: limits.mask,
      summary: summary)
  }

  // Compare the steepest two-pixel rise to a longer transition. A flat or very dark
  // frame without enough distinct steps has no focus estimate.
  private static func detail(_ image: Raster) throws -> QualitySummary.Focus {
    let width = image.width
    let margin = max(7, min(width, image.height) / 16)
    guard min(width, image.height) > margin * 2 else { return .inconclusive }
    let step = max(1, Int(sqrt(Double(width * image.height) / 60000)))
    var ratios: [Double] = []
    for y in stride(from: margin, to: image.height - margin, by: step) {
      try Task.checkCancellation()
      for x in stride(from: margin, to: width - margin, by: step) {
        let i = 3 * (y * width + x) + 1
        for offset in [3, width * 3] {
          let start = Int(image.pixels[i - 6 * offset])
          let end = Int(image.pixels[i + 6 * offset])
          let range = abs(end - start)
          guard range > 7500 else { continue }
          var peak = 0
          for position in -5...5 {
            let j = i + position * offset
            let delta = Int(image.pixels[j + offset]) - Int(image.pixels[j - offset])
            peak = max(peak, abs(delta))
          }
          ratios.append(Double(peak) / Double(range))
        }
      }
    }
    guard ratios.count >= 32 else { return .inconclusive }
    return ratios.sorted()[ratios.count / 2] < 0.27 ? .soft : .defined
  }

  // Test local extrema against a surrounding ring. Keep the strongest spot per tile
  // so fine texture cannot fill the map or cause unbounded allocations.
  private static func dust(_ image: Raster) throws -> [CGPoint] {
    let width = image.width
    let row = 3 * width
    guard min(width, image.height) >= 3 else { return [] }
    let tile = max(12, max(width, image.height) / 128)
    var best = [Int: (score: Int, point: CGPoint)]()
    let pixels = image.pixels
    for y in 1..<(image.height - 1) {
      if y.isMultiple(of: 32) { try Task.checkCancellation() }
      for x in 1..<(width - 1) {
        let i = y * row + 3 * x + 1
        let center = pixels[i]
        let maximum =
          center > pixels[i - 3] && center >= pixels[i + 3]
          && center > pixels[i - row] && center >= pixels[i + row]
        let minimum =
          center < pixels[i - 3] && center <= pixels[i + 3]
          && center < pixels[i - row] && center <= pixels[i + row]
        guard maximum || minimum else { continue }
        let limit = min(x, y, width - x - 1, image.height - y - 1)
        let score = isolation(pixels, index: i, row: row, limit: limit)
        guard score > 0 else { continue }
        let key = y / tile * (width / tile + 1) + x / tile
        if score > best[key]?.score ?? 0 {
          best[key] = (score, CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5))
        }
      }
    }
    return best.sorted {
      $0.value.score == $1.value.score ? $0.key < $1.key : $0.value.score > $1.value.score
    }.prefix(100).map(\.value.point)
  }

  private static func isolation(_ pixels: [UInt16], index: Int, row: Int, limit: Int) -> Int {
    let center = Int(pixels[index])
    for radius in [1, 4, 8] where radius <= limit {
      let dx = 3 * radius
      let dy = row * radius
      guard abs(center - Int(pixels[index + dx])) > 7200 else { continue }
      var low = 65535
      var high = 0
      for offset in [-dx, dx, -dy, dy, -dy - dx, -dy + dx, dy - dx, dy + dx] {
        let value = Int(pixels[index + offset])
        low = min(low, value)
        high = max(high, value)
      }
      let contrast = max(center - high, low - center)
      guard high - low < 6200 else { continue }
      if radius == 1, contrast > 8000 { return contrast - (high - low) }
      if contrast - (high - low) > 12000 { return contrast - (high - low) }
    }
    return 0
  }

  // Require a cast or a nearly solid margin over a substantial span, distinct from
  // the paired interior samples. A uniformly warm photograph is not a yellow border.
  private static func border(_ image: Raster, side: QualitySummary.Side) throws
    -> QualitySummary.Edge?
  {
    let vertical = side == .left || side == .right
    let length = vertical ? image.height : image.width
    let extent = vertical ? image.width : image.height
    guard min(length, extent) >= 32 else { return nil }
    let depth = max(3, extent / 16)
    let fromEnd = side == .right || side == .bottom
    let step = max(1, length / 160)
    let span = Array(stride(from: length / 12, to: length - length / 12, by: step))
    func color(_ x: Int, _ distance: Int) -> SIMD3<Int> {
      let y = fromEnd ? extent - 1 - distance : distance
      let i = (vertical ? x * image.width + y : y * image.width + x) * 3
      return SIMD3(Int(image.pixels[i]), Int(image.pixels[i + 1]), Int(image.pixels[i + 2]))
    }
    let interior = span.map { color($0, depth + depth / 2) }
    var result: QualitySummary.Edge?
    for distance in stride(from: 0, to: depth, by: max(1, depth / 80)) {
      try Task.checkCancellation()
      var cast = 0
      var black = 0
      var white = 0
      for (i, x) in span.enumerated() {
        let outer = color(x, distance)
        let inner = interior[i]
        let yellow = (outer.x + outer.y) / 2 - outer.z
        let adjacent = (inner.x + inner.y) / 2 - inner.z
        let tint = min(outer.x, outer.y) - outer.z
        let bright = min(outer.x, outer.y) > 48000
        if (bright || tint > 14000) && tint > 250 && yellow > 900 && yellow - adjacent > 700 {
          cast += 1
        }
        if outer.max() < 5000 && inner.max() > 8500 { black += 1 }
        if outer.min() > 60500 && inner.min() < 56000 { white += 1 }
      }
      let yellow = cast * (result?.yellow == true ? 4 : 3) > span.count
      guard yellow || max(black, white) * 3 > 2 * span.count else { break }
      result = QualitySummary.Edge(side: side, yellow: yellow, depth: distance + 1)
    }
    return result
  }

  private struct Limits {
    let low, high: Int
    let mask: CGImage?
  }

  private static func clipped(_ image: Raster, overlay: Bool) throws -> Limits {
    let step = (max(image.width, image.height) + 899) / 900
    let width = (image.width + step - 1) / step
    let height = (image.height + step - 1) / step
    var bytes = [UInt8](repeating: 0, count: overlay ? width * height * 4 : 0)
    var low = 0
    var high = 0
    let pixels = image.pixels
    for y in 0..<image.height {
      if y.isMultiple(of: 32) { try Task.checkCancellation() }
      for x in 0..<image.width {
        let i = (y * image.width + x) * 3
        let black = min(pixels[i], pixels[i + 1], pixels[i + 2]) == 0
        let white = max(pixels[i], pixels[i + 1], pixels[i + 2]) == 65535
        if black { low += 1 }
        if white { high += 1 }
        guard overlay, black || white else { continue }
        let j = (y * height / image.height * width + x * width / image.width) * 4
        if black {
          bytes[j + 1] = 110
          bytes[j + 2] = 175
        }
        if white { bytes[j] = 175 }
        bytes[j + 3] = 175
      }
    }
    guard overlay, low + high > 0 else { return Limits(low: low, high: high, mask: nil) }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
      let mask = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    else { throw CocoaError(.fileWriteUnknown) }
    return Limits(low: low, high: high, mask: mask)
  }
}
