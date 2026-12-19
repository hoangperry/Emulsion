import Foundation

// Estimate a relative gain per scanner column from unexposed inter-frame gaps.
// Work in scanner coordinates even though the frame boundaries are deskewed.
enum FlatField {
  static func compensate(
    _ image: Raster, rows: [Range<Int>], span: Range<Int>,
    horizontal: Bool, slope: Double
  ) -> Raster? {
    let length = max(image.width, image.height)
    let width = min(image.width, image.height)
    let gaps = separators(rows, span: span)
    guard gaps.count >= 2 else { return nil }
    let cosine = 1 / sqrt(1 + slope * slope)
    @Sendable func column(_ u: Int, _ v: Int) -> Int {
      let mid = Double(width - 1) / 2
      return Int(
        (mid + cosine * (Double(u) - mid + slope * (Double(v) - Double(length - 1) / 2))).rounded())
    }
    guard
      let lookup = profile(image, span: span, gaps: gaps, horizontal: horizontal, column: column)
    else { return nil }
    let rowRange = horizontal ? span : 0..<length
    let columns = horizontal ? 0..<length : span
    var pixels = image.pixels
    RasterRows.update(&pixels, width: image.width, rows: rowRange) { y, row in
      for x in columns {
        let index = horizontal ? column(y, x) : column(x, y)
        guard lookup.indices.contains(index) else { continue }
        let gain = lookup[index]
        let i = x * 3
        row[i] = UInt16(min(65535, Double(row[i]) * gain.x + 0.5))
        row[i + 1] = UInt16(min(65535, Double(row[i + 1]) * gain.y + 0.5))
        row[i + 2] = UInt16(min(65535, Double(row[i + 2]) * gain.z + 0.5))
      }
    }
    guard !Task.isCancelled else { return nil }
    return Raster(width: image.width, height: image.height, pixels: pixels, dpi: image.dpi)
  }

  private static func separators(_ rows: [Range<Int>], span: Range<Int>) -> [Int] {
    zip(rows, rows.dropFirst()).compactMap { a, b -> Int? in
      let size = b.lowerBound - a.upperBound
      guard size > max(7, span.count / 55), size < span.count / 4 else { return nil }
      return a.upperBound + size / 2
    }
  }

  static func hasClippedBase(
    _ image: Raster, rows: [Range<Int>], span: Range<Int>, horizontal: Bool
  ) -> Bool {
    separators(rows, span: span).contains { position in
      var saturated = 0
      for index in span {
        let pixel = horizontal ? index * image.width + position : position * image.width + index
        if image.pixels[pixel * 3] >= 65530 { saturated += 1 }
      }
      return saturated * 20 > span.count
    }
  }

  private static func profile(
    _ image: Raster, span: Range<Int>, gaps: [Int], horizontal: Bool, column: (Int, Int) -> Int
  ) -> [SIMD3<Double>]? {
    let width = min(image.width, image.height)
    func offset(_ u: Int, _ v: Int) -> Int {
      3 * (horizontal ? u * image.width + v : v * image.width + u)
    }
    var gains = Array(repeating: SIMD3<Double>(repeating: 1), count: width)
    let step = max(1, span.count / 500)
    for c in 0...2 {
      var samples = [[Double]](repeating: [], count: width)
      let profiles = gaps.map { v in
        let line = span.map { u in
          (-2...2).map { d in Double(image.pixels[offset(u, v + d) + c]) }.sorted()[2]
        }
        return (v, line, line.sorted()[line.count / 2])
      }
      // All gaps share one film base. Normalizing each gap separately would
      // mix changes in scanner gain with the sideways motion of tilted film.
      let medians = profiles.map { $0.2 }.sorted()
      let target = medians[medians.count / 2]
      guard target > 500 else { return nil }
      for (v, line, median) in profiles where abs(median - target) < 0.30 * target {
        for (i, value) in line.enumerated() {
          let x = column(span.lowerBound + i, v)
          if samples.indices.contains(x), value > target * 0.4, value < target * 1.9 {
            samples[x].append(target / value)
          }
        }
      }
      var previous = 1.0
      var first: Int?
      for x in 0..<width {
        let values = samples[max(0, x - step)...min(width - 1, x + step)].flatMap { $0 }.sorted()
        if values.count >= step * 2 {
          previous = values[values.count / 2]
          if first == nil { first = x }
        }
        gains[x][c] = previous
      }
      guard let start = first else { return nil }
      for x in 0..<start { gains[x][c] = gains[start][c] }
    }
    return gains
  }
}
