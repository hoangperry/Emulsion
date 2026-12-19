import Foundation

extension PassProcessor {
  static func clean(_ first: Raster, infrared: Raster) throws -> PassResult {
    try checkGeometry(first, infrared)
    let mask = try InfraredMask(infrared)
    var output = first.pixels
    var count = 0
    var focus: Int?
    for y in 0..<first.height {
      if y.isMultiple(of: 32) { try Task.checkCancellation() }
      let row = y * first.width
      for i in row..<(row + first.width) where mask.marked[i] {
        guard let color = mask.replacement(first, at: i) else { continue }
        for c in 0..<3 { output[3 * i + c] = UInt16(color[c].rounded()) }
        count += 1
        if focus == nil { focus = i }
      }
    }
    let result = Raster(width: first.width, height: first.height, pixels: output, dpi: first.dpi)
    return PassResult(image: result, mode: .infrared, count: count, focus: focus)
  }
}

private struct InfraredMask {
  let marked: [Bool]
  private let directions: [(x: Int, y: Int)] = [(1, 0), (0, 1), (1, 1), (1, -1)]
  private static var invalid: Scanner.Failure {
    Scanner.Failure(
      tr(
        "Kiểm tra kênh IR. Cần ảnh xám cùng vùng phim, nền sáng và bụi tối, với ít điểm bị che.",
        "Check the IR channel. Use a matching grayscale scan with a bright background and sparse dark defects."
      ))
  }

  init(_ infrared: Raster) throws {
    let width = infrared.width
    let height = infrared.height
    var mask = [Bool](repeating: false, count: width * height)
    var count = 0
    var lit = 0
    let radius = 5
    let steps = directions.map { ($0.x + $0.y * width) * radius * 3 }
    for y in 0..<height {
      if y.isMultiple(of: 32) { try Task.checkCancellation() }
      for x in 0..<width {
        let i = (y * width + x) * 3
        let value = Int(infrared.pixels[i])
        guard abs(Int(infrared.pixels[i + 1]) - value) <= 64,
          abs(Int(infrared.pixels[i + 2]) - value) <= 64
        else { throw Self.invalid }
        if value > 4096 { lit += 1 }
        guard x >= radius, x < width - radius, y >= radius, y < height - radius else { continue }
        // Require a local drop of at least 18% on both sides in two directions.
        // A single edge or gradual falloff is insufficient to mark the pixel.
        let threshold = value * 100 / 82 + 512
        var votes = 0
        for step in steps {
          let lower = min(infrared.pixels[i - step], infrared.pixels[i + step])
          if Int(lower) > threshold { votes += 1 }
        }
        if votes >= 2 {
          mask[i / 3] = true
          count += 1
        }
      }
    }
    guard lit > mask.count / 4, count <= mask.count / 20 else { throw Self.invalid }
    marked = mask
  }

  // Only interpolate across narrow gaps, preferring the direction with the least
  // color change. Never use another repaired pixel as a donor.
  func replacement(_ image: Raster, at i: Int) -> SIMD3<Double>? {
    let x = i % image.width
    let y = i / image.width
    func donor(_ dx: Int, _ dy: Int) -> (color: SIMD3<Double>, distance: Double)? {
      for step in 1...9 {
        let u = x + dx * step
        let v = y + dy * step
        guard u >= 0, u < image.width, v >= 0, v < image.height else { return nil }
        let index = v * image.width + u
        if marked[index] { continue }
        let p = 3 * index
        let color = SIMD3(
          Double(image.pixels[p]), Double(image.pixels[p + 1]), Double(image.pixels[p + 2]))
        return (color, Double(step))
      }
      return nil
    }
    var best: SIMD3<Double>?
    var cost = Double.infinity
    for (dx, dy) in directions {
      guard let a = donor(dx, dy), let b = donor(-dx, -dy) else { continue }
      let span = a.distance + b.distance
      let delta = a.color - b.color
      let score = sqrt((delta * delta).sum()) + span * 160
      if score < cost {
        best = (a.color * b.distance + b.color * a.distance) / span
        cost = score
      }
    }
    return best
  }
}
