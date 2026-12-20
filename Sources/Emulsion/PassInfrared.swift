import Foundation

enum InfraredSensitivity: Int, Sendable {
  // Minimum local decrease in transmitted light, in percent.
  case low = 30
  case normal = 18
  case high = 10
}

struct InfraredSettings: Equatable, Sendable {
  var sensitivity: InfraredSensitivity = .normal
  var protectEdges = true
}

struct InfraredInspection: Sendable {
  let brightness: Int
  let region: InfraredRegion
  let repairs: [Int]
}

struct InfraredRegion: Sendable {
  enum Kind: Equatable, Sendable {
    case entire, center
    case frames(Int)
  }

  let kind: Kind
  private let frames: [CGRect]
  private let toFilm: CGAffineTransform

  init(_ original: Raster, protectEdges: Bool) throws {
    let bounds = CGRect(x: 0, y: 0, width: original.width, height: original.height)
    guard protectEdges else {
      kind = .entire
      frames = [bounds]
      toFilm = .identity
      return
    }
    // Detect on a small copy. Never rotate, resample or flat-field the registered TIFFs.
    let proxy = try ColorEngine.render(
      Strip(image: original, frames: []), frame: Frame(rect: bounds),
      adjust: Adjust(negative: false), maxSide: 2048)
    let strip = StripDetector.detect(proxy)
    try Task.checkCancellation()
    let size = CGRect(x: 0, y: 0, width: proxy.width, height: proxy.height)
    guard !strip.frames.isEmpty, strip.frames.count > 1 || strip.frames[0].rect != size else {
      // When neither rail is known, leave an equal margin on all four sides.
      kind = .center
      frames = [bounds.insetBy(dx: bounds.width / 6, dy: bounds.height / 6)]
      toFilm = .identity
      return
    }
    kind = .frames(strip.frames.count)
    frames = strip.frames.map { $0.rect.insetBy(dx: 1, dy: 1) }
    // Invert the deskew sampler at pixel centers. Rounding the proxy dimensions
    // can leave slightly different scale factors along the two axes.
    let slope = strip.deskewSlope
    let cosine = 1 / sqrt(1 + slope * slope)
    let sine = slope * cosine
    let scaleX = size.width / bounds.width
    let scaleY = size.height / bounds.height
    toFilm = CGAffineTransform(
      a: scaleX * cosine, b: scaleX * sine, c: -scaleY * sine, d: scaleY * cosine,
      tx: size.midX * (1 - cosine) + size.midY * sine,
      ty: size.midY * (1 - cosine) - size.midX * sine)
  }

  func contains(_ x: Int, _ y: Int) -> Bool {
    if kind == .entire { return true }
    let point = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5).applying(toFilm)
    return frames.contains { $0.contains(point) }
  }

  // Convert the exposed area to scanner pixels. Protected glass and film
  // should not make an opaque or densely marked image look safe to clean.
  var estimatedPixelCount: Int {
    let area = frames.reduce(0.0) { $0 + $1.width * $1.height }
    let scale = toFilm.a * toFilm.d - toFilm.b * toFilm.c
    return Int((area / scale).rounded())
  }
}

extension PassProcessor {
  static func clean(
    _ first: Raster, infrared: Raster, settings: InfraredSettings = InfraredSettings()
  ) throws -> PassResult {
    try checkGeometry(first, infrared)
    let region = try InfraredRegion(first, protectEdges: settings.protectEdges)
    let mask = try InfraredMask(infrared, region: region, sensitivity: settings.sensitivity)
    var output = first.pixels
    var repairs = [Int]()
    for y in 0..<first.height {
      if y.isMultiple(of: 32) { try Task.checkCancellation() }
      let row = y * first.width
      for i in row..<(row + first.width) where mask.marked[i] {
        guard let color = mask.replacement(first, at: i) else { continue }
        for c in 0..<3 { output[3 * i + c] = UInt16(color[c].rounded()) }
        repairs.append(i)
      }
    }
    let result = Raster(width: first.width, height: first.height, pixels: output, dpi: first.dpi)
    let inspection = InfraredInspection(
      brightness: mask.brightness, region: region, repairs: repairs)
    return PassResult(
      image: result, mode: .infrared, count: repairs.count, focus: repairs.first,
      inspection: inspection)
  }
}

private struct InfraredMask {
  let marked: [Bool]
  let region: InfraredRegion
  let brightness: Int
  private let directions: [(x: Int, y: Int)] = [(1, 0), (0, 1), (1, 1), (1, -1)]
  private static var invalid: Scanner.Failure {
    Scanner.Failure(
      tr(
        "Kiểm tra kênh IR. Cần ảnh xám cùng vùng phim, nền sáng và bụi tối, với ít điểm bị che.",
        "Check the IR channel. Use a matching grayscale scan with a bright background and sparse dark defects."
      ))
  }

  init(_ infrared: Raster, region: InfraredRegion, sensitivity: InfraredSensitivity) throws {
    self.region = region
    let width = infrared.width
    let height = infrared.height
    var mask = [Bool](repeating: false, count: width * height)
    var count = 0
    var dark = 0
    var total = 0
    let inspected = min(mask.count, region.estimatedPixelCount)
    guard inspected > 0 else { throw Self.invalid }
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
        total += value
        if value <= 4096 && region.contains(x, y) {
          dark += 1
          guard dark * 4 < inspected * 3 else { throw Self.invalid }
        }
        guard x >= radius, x < width - radius, y >= radius, y < height - radius else { continue }
        // Require a local drop on both sides in two directions.
        // A single edge or gradual falloff is insufficient to mark the pixel.
        if Self.isDefect(infrared.pixels, at: i, steps: steps, sensitivity: sensitivity)
          && region.contains(x, y)
        {
          mask[i / 3] = true
          count += 1
          guard count <= inspected / 20 else { throw Self.invalid }
        }
      }
    }
    marked = mask
    brightness = Int((Double(total) * 100 / Double(mask.count * 65535)).rounded())
  }

  private static func isDefect(
    _ pixels: [UInt16], at i: Int, steps: [Int],
    sensitivity: InfraredSensitivity
  ) -> Bool {
    let threshold = Int(pixels[i]) * 100 / (100 - sensitivity.rawValue) + 512
    var votes = 0
    for step in steps where Int(min(pixels[i - step], pixels[i + step])) > threshold {
      votes += 1
    }
    return votes >= 2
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
        guard u >= 0, u < image.width, v >= 0, v < image.height, region.contains(u, v) else {
          return nil
        }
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
