import Foundation

extension PassProcessor {
  static func merge(_ first: Raster, _ second: Raster) throws -> PassResult {
    try checkGeometry(first, second)
    let samples = PassAlignment.samples(in: first)
    let (dx, dy) = try PassAlignment.offset(first, second, samples)
    let delta = 3 * (first.width * dy + dx)
    let curves = try (0..<3).map { c in
      try PassCurve(first, second, indices: samples, channel: c, delta: delta)
    }
    let width = first.width
    var output = first.pixels
    var count = 0
    var focus: Int?
    let columns = max(0, -dx)..<min(width, width - dx)
    for y in max(0, -dy)..<min(first.height, first.height - dy) {
      if y.isMultiple(of: 16) { try Task.checkCancellation() }
      for x in columns {
        let index = y * width + x
        for c in 0..<3 {
          let i = index * 3 + c
          let a = Int(first.pixels[i])
          let b = Int(second.pixels[i + delta])
          output[i] = curves[c].fuse(a, b)
          if (a == 0 || a == 65535) && b > 0 && b < 65535 {
            count += 1
            if focus == nil { focus = index }
          }
        }
      }
    }
    let image = Raster(width: width, height: first.height, pixels: output, dpi: first.dpi)
    return PassResult(image: image, mode: .merge, count: count, focus: focus, dx: dx, dy: dy)
  }
}

private struct PassMoments {
  var xx = 0.0, yy = 0.0, xy = 0.0, x = 0.0, y = 0.0, n = 0.0
  mutating func add(_ a: Double, _ b: Double) {
    x += a
    y += b
    xx += a * a
    xy += a * b
    yy += b * b
    n += 1
  }
  var covariance: Double { xy - x * y / n }
  var variance: Double { xx - x * x / n }
  var coefficient: Double {
    let other = yy - y * y / n
    guard n > 0, min(variance, other) > n * 400 else { return 0 }
    return covariance / sqrt(variance * other)
  }
}

private enum PassAlignment {
  static var mismatch: Scanner.Failure {
    Scanner.Failure(
      tr(
        "Không đủ chi tiết trùng khớp. Dùng hai bản quét của cùng vùng phim, không xoay hoặc dịch phim.",
        "Not enough matching detail. Scan the same area twice without moving or rotating the film."
      ))
  }

  static func samples(in image: Raster) -> [Int] {
    func positions(_ length: Int) -> [Int] {
      let edge = max(5, length / 8)
      let count = min(68, length - 2 * edge)
      return (0..<count).map { edge + $0 * (length - 2 * edge) / count }
    }
    let columns = positions(image.width)
    return positions(image.height).flatMap { y in columns.map { 3 * (y * image.width + $0) } }
  }

  // Score limited local differences separately so the film holder and bright borders
  // cannot dominate the alignment. Keep both input grids on integer pixel centers.
  private struct Sample {
    let tone: Double
    let horizontal: Double
    let vertical: Double
    init(_ image: Raster, _ i: Int) {
      func light(_ index: Int) -> Double {
        let sum =
          Int(image.pixels[index]) + Int(image.pixels[index + 1])
          + Int(image.pixels[index + 2])
        return Double(sum) / 3
      }
      tone = light(i)
      horizontal = min(3500, max(-3500, light(i + 6) - tone))
      vertical = min(3500, max(-3500, light(i + 6 * image.width) - tone))
    }
  }

  private struct Offset {
    let x: Int
    let y: Int
    let score: Double
  }

  static func offset(_ first: Raster, _ second: Raster, _ indices: [Int]) throws -> (Int, Int) {
    let radius = min(24, min(first.width, first.height) / 12)
    let reference = indices.map { Sample(first, $0) }
    var scores: [Offset] = []
    for dy in -radius...radius {
      try Task.checkCancellation()
      for dx in -radius...radius {
        let delta = 3 * (dy * first.width + dx)
        var tone = PassMoments()
        var detail = PassMoments()
        for i in indices.indices {
          let a = reference[i]
          let b = Sample(second, indices[i] + delta)
          tone.add(a.tone, b.tone)
          detail.add(a.horizontal, b.horizontal)
          detail.add(a.vertical, b.vertical)
        }
        let score = tone.coefficient * 0.45 + detail.coefficient * 0.55
        scores.append(Offset(x: dx, y: dy, score: score))
      }
    }
    guard let best = scores.max(by: { $0.score < $1.score }), best.score > 0.74,
      !scores.contains(where: {
        max(abs($0.x - best.x), abs($0.y - best.y)) > 2 && $0.score > best.score - 0.006
      })
    else { throw mismatch }
    return (best.x, best.y)
  }
}

private struct PassCurve {
  let scale: Double
  let bias: Double
  let floor: Double
  let normalization: Double

  // Fit each scanner channel on common, unsaturated samples, then map the union
  // of the two measured ranges to a single 16-bit interval.
  init(_ first: Raster, _ second: Raster, indices: [Int], channel: Int, delta: Int) throws {
    var fit = PassMoments()
    for index in indices {
      let a = Double(first.pixels[index + channel])
      let b = Double(second.pixels[index + channel + delta])
      if min(a, b) > 128 && max(a, b) < 65000 { fit.add(b, a) }
    }
    guard fit.n >= 12, fit.coefficient >= 0.85 else { throw PassAlignment.mismatch }
    scale = fit.covariance / fit.variance
    guard (0.06...16).contains(scale) else { throw PassAlignment.mismatch }
    bias = (fit.y - scale * fit.x) / fit.n
    floor = min(0, bias)
    normalization = 65535 / (max(65535, 65535 * scale + bias) - floor)
  }

  // Prefer the brighter sample for shadow detail, rolling off its weight as it
  // approaches saturation. An endpoint contributes nothing when the other scan is valid.
  private static let weights = (0...65535).map { value -> Double in
    let margin = Double(min(value, 65535 - value))
    return min(1, margin / 4096) * (0.15 + Double(value) / 65535)
  }

  func fuse(_ a: Int, _ b: Int) -> UInt16 {
    let left = Self.weights[a]
    let right = Self.weights[b]
    guard left + right > 0 else { return UInt16(a) }
    let value = (Double(a) * left + (Double(b) * scale + bias) * right) / (left + right)
    return UInt16(min(65534, max(1, (value - floor) * normalization + 0.5)))
  }
}
