import Foundation

struct CalibrationReading: Sendable {
  let width: Double?
  let edges: Int
  let map: [Double?]
  let low: Double
  let high: Double
  let span: Double
  let rings: Bool

  var uneven: Bool {
    let widths = map.compactMap { $0 }.sorted()
    guard widths.count >= 5 else { return false }
    // Ignore isolated outliers in either direction.
    return widths[widths.count - 2] > widths[1] * 1.35
  }

  static func measure(_ image: Raster) throws -> Self {
    guard image.hasValidDimensions, image.width * image.height * 3 == image.pixels.count,
      min(image.width, image.height) >= 48
    else {
      throw Scanner.Failure(
        tr("Cần ảnh TIFF từ 48 × 48 px.", "Use a TIFF measuring at least 48 × 48 pixels."))
    }
    let range = try tonalRange(image)
    let sites = try edgeWidths(image)
    let widths = sites.flatMap { $0 }
    return Self(
      width: widths.count >= 8 ? median(widths) : nil, edges: widths.count,
      map: sites.map { $0.count >= 3 ? median($0) : nil },
      low: range.low, high: range.high, span: range.span, rings: try radialFringes(image))
  }

  private static func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    return (sorted[sorted.count / 2] + sorted[(sorted.count - 1) / 2]) * 0.5
  }

  private struct TonalRange {
    let low: Double
    let high: Double
    let span: Double
  }

  // Count pixels with any channel near a limit. The average 1st–99th percentile
  // span of the three channels discounts isolated dust and bright outliers.
  private static func tonalRange(_ image: Raster) throws -> TonalRange {
    var bins = Array(repeating: 0, count: 3 * 4096)
    let rgb = image.pixels
    let count = rgb.count / 3
    var low = 0
    var high = 0
    for i in stride(from: 0, to: rgb.count, by: 3) {
      if i % (3 * 65536) == 0 { try Task.checkCancellation() }
      if min(rgb[i], rgb[i + 1], rgb[i + 2]) <= 128 { low += 1 }
      if max(rgb[i], rgb[i + 1], rgb[i + 2]) >= 65407 { high += 1 }
      for c in 0..<3 { bins[c * 4096 + Int(rgb[i + c] >> 4)] += 1 }
    }
    func value(_ c: Int, _ rank: Int) -> Int {
      var total = 0
      for i in 0..<4096 {
        total += bins[c * 4096 + i]
        if total > rank { return i }
      }
      return 4095
    }
    let trim = count / 100
    let spans = (0..<3).map { value($0, count - trim - 1) - value($0, trim) }
    return TonalRange(
      low: Double(low) / Double(count), high: Double(high) / Double(count),
      span: Double(spans.reduce(0, +)) / (3 * 4095))
  }

  // Choose one high-contrast transition per tile, at native image resolution.
  // Bound the number of tiles for full strips while preserving edge widths.
  private static func edgeWidths(_ image: Raster) throws -> [[Double]] {
    let pitch = max(24, Int(sqrt(Double(image.width * image.height) / 9000)))
    var cells = Array(repeating: [Double](), count: 9)
    let row = 3 * image.width
    for top in stride(from: 15, to: image.height - 15, by: pitch) {
      try Task.checkCancellation()
      for left in stride(from: 15, to: image.width - 15, by: pitch) {
        let x = min(left + pitch / 2, image.width - 15)
        let y = min(top + pitch / 2, image.height - 15)
        let xRange = max(15, x - 12)..<min(image.width - 15, x + 12)
        let yRange = max(15, y - 12)..<min(image.height - 15, y + 12)
        if let width = transition(image.pixels, xRange, yRange, row) {
          let cell = (y * 3 / image.height) * 3 + x * 3 / image.width
          cells[cell].append(width)
        }
      }
    }
    return cells
  }

  private static func transition(
    _ rgb: [UInt16], _ xs: Range<Int>, _ rows: Range<Int>, _ row: Int
  ) -> Double? {
    var best = 700
    var center = 0
    var step = 0
    for y in rows where y.isMultiple(of: 2) {
      for x in xs where x.isMultiple(of: 2) {
        let i = y * row + x * 3 + 1
        let dx = abs(Int(rgb[i + 9]) - Int(rgb[i - 9]))
        let dy = abs(Int(rgb[i + 3 * row]) - Int(rgb[i - 3 * row]))
        if max(dx, dy) > best {
          best = max(dx, dy)
          center = i
          step = dx > dy ? 3 : row
        }
      }
    }
    guard step != 0 else { return nil }
    let cross = step == 3 ? row : 3
    let profile: [Double] = (-14...14).map {
      let i = center + $0 * step
      return Double(Int(rgb[i - cross]) + Int(rgb[i]) + Int(rgb[i + cross])) / 3
    }
    return widthOfStep(profile)
  }

  // Interpolate the 10–90% transition of a single, mostly monotone green
  // channel edge. Reject clipped ends, multiple transitions and noisy plateaus.
  private static func widthOfStep(_ profile: [Double]) -> Double? {
    let low = profile.prefix(3).reduce(0, +) / 3
    let high = profile.suffix(3).reduce(0, +) / 3
    guard abs(high - low) >= 1350, min(low, high) > 128, max(low, high) < 65407 else {
      return nil
    }
    let curve = profile.map { ($0 - low) / (high - low) }
    var peak = 0.0
    for sample in curve {
      guard sample >= peak - 0.12, sample <= 1.12 else { return nil }
      peak = max(peak, sample)
    }
    func crossing(_ q: Double) -> Double? {
      guard let i = curve.firstIndex(where: { $0 >= q }), i > 0 else { return nil }
      return Double(i - 1) + (q - curve[i - 1]) / (curve[i] - curve[i - 1])
    }
    guard let mid = crossing(0.5), abs(mid - 14) <= 4,
      let start = crossing(0.1), let end = crossing(0.9), end > start
    else { return nil }
    return end - start
  }

  // Look for repeated, concentric changes in red/blue balance. A scene with
  // circular decoration can also trigger this cue. It is never a diagnosis.
  private static func radialFringes(_ image: Raster) throws -> Bool {
    let rays = (0..<16).map { i in
      let angle = Double(i) * .pi / 8
      return CGPoint(x: cos(angle), y: sin(angle))
    }
    let unit = Double(min(image.width, image.height))
    let columns = min(32, Int(Double(image.width) / unit * 12))
    let rows = min(32, Int(Double(image.height) / unit * 12))
    for y in 1..<rows {
      try Task.checkCancellation()
      let cy = Double(image.height * y) / Double(rows)
      for x in 1..<columns {
        let cx = Double(image.width * x) / Double(columns)
        let radius = min(cx, cy, Double(image.width) - cx, Double(image.height) - cy, unit * 0.47)
        guard radius >= 34 else { continue }
        if hasBands(image, rays, cx, cy, radius) { return true }
      }
    }
    return false
  }

  private static func hasBands(
    _ image: Raster, _ rays: [CGPoint], _ cx: Double, _ cy: Double, _ radius: Double
  ) -> Bool {
    var previous = [Double](repeating: 0, count: rays.count)
    var direction = 0
    var changes = 0
    for band in 1...40 {
      let distance = radius * Double(band) / 41
      var votes = 0
      for (i, ray) in rays.enumerated() {
        let x = Int(cx + ray.x * distance)
        let y = Int(cy + ray.y * distance)
        let index = (y * image.width + x) * 3
        let red = Double(image.pixels[index])
        let blue = Double(image.pixels[index + 2])
        let balance = (red - blue) / max(8000, red + blue)
        let delta = balance - previous[i]
        previous[i] = balance
        if abs(delta) > 0.007 { votes += delta > 0 ? 1 : -1 }
      }
      if band > 1 && abs(votes) >= 12 {
        if direction * votes < 0 { changes += 1 }
        direction = votes
      }
    }
    return changes >= 5
  }
}
