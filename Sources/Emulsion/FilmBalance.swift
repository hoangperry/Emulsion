import Foundation

/// The strip owns the dye curves. A crop changes print contrast, never the neutral axis.
/// See the OptiScan 135 development notes linked from the README for the underlying idea.
struct FilmBalance: Sendable {
  private typealias RGB = SIMD3<Double>
  private let density: [[Double]]
  private let clear: RGB
  private let span: RGB

  var estimatedBase: FilmBase? {
    let result = FilmBase(red: UInt16(clear.x), green: UInt16(clear.y), blue: UInt16(clear.z))
    return result.isValid ? result : nil
  }

  static func measure(_ strip: Strip) throws -> Self {
    try Task.checkCancellation()
    guard strip.image.hasValidDimensions else { throw CocoaError(.fileReadCorruptFile) }
    let complete = strip.frames.filter { !$0.partial }
    let frames = complete.isEmpty ? strip.frames : complete
    var samples = [[Double]](repeating: [], count: 3)
    let budget = max(512, 64000 / max(1, frames.count))
    for frame in frames {
      try eachPixel(strip.image, area: frame.rect, budget: budget) { pixel in
        for channel in 0..<3 { samples[channel].append(pixel[channel]) }
      }
    }
    let levels = samples.map { channel in
      let sorted = channel.sorted()
      return landmarks(sorted, tail: 0.001)
    }
    return try fit(levels, count: frames.count)
  }

  // Keep the same channel landmarks for strip estimates and stored roll profiles.
  static func landmarks(_ sorted: [Double], tail: Double) -> [Double] {
    let distances = [0.02, 0.10, 0.25, 0.50, 0.75, 0.90, 0.98]
    return [percentile(sorted, 1 - tail)] + distances.map { percentile(sorted, 1 - $0) }
      + [percentile(sorted, tail)]
  }

  static func fit(_ levels: [[Double]], count: Int) throws -> Self {
    guard levels.count == 3, levels.allSatisfy({ $0.count == 9 }) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var clear = RGB.zero
    var span = RGB.zero
    for c in 0..<3 {
      clear[c] = levels[c][0]
      span[c] = max(0.32, log(clear[c] / levels[c][8]))
    }
    // Regularize flat or repeated steps. Only a well-populated strip supports a strong
    // correction for the different contrast of the red, green and blue layers.
    let strength = min(0.92, 0.55 + 0.1 * Double(count))
    let densities = try (0..<3).map { c in
      var knots: [CGPoint] = [.zero]
      for i in 1...7 where c != 1 {
        let x = log(clear[c] / levels[c][i]) / span[c]
        let y = log(clear.y / levels[1][i]) / span.y
        let previous = knots.last ?? .zero
        guard x - previous.x > 0.012, y > previous.y, x < 0.99, y < 0.99 else { continue }
        knots.append(CGPoint(x: x, y: y))
      }
      knots.append(CGPoint(x: 1, y: 1))
      return try densityTable(clear: clear[c], span: span[c], knots: knots, strength: strength)
    }
    return Self(density: densities, clear: clear, span: span)
  }

  private static func densityTable(clear: Double, span: Double, knots: [CGPoint], strength: Double)
    throws -> [Double]
  {
    try Task.checkCancellation()
    var segment = knots.count - 1
    return (0...65535).map { value in
      let x = log(clear / max(1, Double(value))) / span
      guard x > 0, x < 1 else { return x }
      while segment > 1 && x < knots[segment - 1].x { segment -= 1 }
      let left = knots[segment - 1]
      let right = knots[segment]
      let weight = (x - left.x) / (right.x - left.x)
      let aligned = left.y + weight * (right.y - left.y)
      return x + strength * (aligned - x)
    }
  }

  private static func percentile(_ sorted: [Double], _ p: Double) -> Double {
    guard !sorted.isEmpty else { return 1 }
    return sorted[Int((Double(sorted.count - 1) * p).rounded())]
  }

  static func eachPixel(
    _ image: Raster, area: CGRect, budget: Int, visit: (SIMD3<Double>) -> Void
  ) throws {
    let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let region = area.integral.intersection(bounds)
    guard !region.isEmpty else { return }
    let inner = region.insetBy(dx: floor(region.width * 0.04), dy: floor(region.height * 0.04))
    let step = max(1, Int(sqrt(inner.width * inner.height / Double(budget)).rounded()))
    for y in stride(from: Int(inner.minY), to: Int(inner.maxY), by: step) {
      try Task.checkCancellation()
      for x in stride(from: Int(inner.minX), to: Int(inner.maxX), by: step) {
        let i = (y * image.width + x) * 3
        let rgb = RGB(
          Double(image.pixels[i]), Double(image.pixels[i + 1]), Double(image.pixels[i + 2]))
        // Exclude opaque holder edges, uncovered bed and invalid sensor values.
        if rgb.min() >= 8 && rgb.min() < 61000 { visit(rgb) }
      }
    }
  }

  func curves(_ image: Raster, area: CGRect, edit: Adjust) throws -> [[Double]] {
    var tones = [Double]()
    try Self.eachPixel(image, area: area, budget: 16000) { pixel in
      let red = density[0][Int(pixel.x)]
      let green = density[1][Int(pixel.y)]
      let blue = density[2][Int(pixel.z)]
      tones.append(0.2126 * red + 0.7152 * green + 0.0722 * blue)
    }
    tones.sort()
    let black = Self.percentile(tones, 0.004)
    let range = max(0.36, Self.percentile(tones, 0.996) - black)
    let middle = (Self.percentile(tones, 0.5) - black) / range
    let pivot = min(0.135, max(-0.135, (0.5 - middle) * 0.48))
    let slope = 5.8 * sqrt(edit.gamma)
    let toe = 1 / (1 + exp(slope / 2))
    let base = edit.filmBase.map { RGB(Double($0.red), Double($0.green), Double($0.blue)) }
    return try (0..<3).map { c in
      try Task.checkCancellation()
      let shift = base.map { log($0[c] / clear[c]) / span[c] } ?? 0
      return density[c].map { value in
        let x = (value + shift - black) / range
        let t = x + pivot * max(0, 4 * x * (1 - x))
        let sigmoid = 1 / (1 + exp((0.5 - t) * slope))
        return 0.04 + 0.92 * (sigmoid - toe) / (1 - 2 * toe)
      }
    }
  }
}
