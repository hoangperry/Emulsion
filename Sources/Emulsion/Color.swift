import Foundation

private typealias RGB = SIMD3<Double>

private func mappedRGB(_ image: Raster, _ table: [[Double]], at i: Int) -> RGB {
  RGB(
    table[0][Int(image.pixels[i])], table[1][Int(image.pixels[i + 1])],
    table[2][Int(image.pixels[i + 2])])
}

enum ColorEngine {
  private static let white = 65535.0

  static func render(
    _ strip: Strip, frame: Frame, adjust: Adjust, maxSide: Int, averageArea: Bool = false,
    sampleArea: CGRect? = nil
  ) throws -> Raster {
    let image = strip.image
    guard image.hasValidDimensions, adjust.isValid, maxSide >= 0,
      frame.rect.width > 0, frame.rect.height > 0,
      frame.rect.minX.isFinite, frame.rect.minY.isFinite,
      frame.rect.maxX.isFinite, frame.rect.maxY.isFinite
    else { throw CocoaError(.fileReadCorruptFile) }
    let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let geometry = FilmBorder(strip, frame: frame, edit: adjust)
    let area = geometry.output
    let sample = (sampleArea ?? geometry.sample).integral.intersection(bounds).intersection(area)
    guard !area.isEmpty, !sample.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
    let scale = maxSide > 0 ? min(1, Double(maxSide) / max(area.width, area.height)) : 1
    let w = max(1, Int((area.width * scale).rounded()))
    let h = max(1, Int((area.height * scale).rounded()))
    let rotation = (adjust.turns % 4 + 4) % 4
    let width = rotation % 2 == 0 ? w : h
    let height = rotation % 2 == 0 ? h : w
    let source =
      geometry.isolateBalance
      ? Strip(image: image, frames: [Frame(rect: sample)]) : strip
    let table = try conversionTable(source, area: sample, adjust: adjust)
    let grade = Grade(adjust)
    let levels = levelTable(adjust)
    var output = [UInt16](repeating: 0, count: w * h * 3)
    let sampler = averageArea && scale < 1 ? AreaSampler(area: area, width: w, height: h) : nil
    let columns = (0..<w).map { Int(area.minX + (Double($0) + 0.5) * area.width / Double(w)) }
    for y in 0..<h {
      if y % 32 == 0 { try Task.checkCancellation() }
      let row = Int(area.minY + (Double(y) + 0.5) * area.height / Double(h)) * image.width
      for x in 0..<w {
        let i = 3 * (row + columns[x])
        let rgb = sampler?.read(image, table, x, y) ?? mappedRGB(image, table, at: i)
        let pixel = grade.apply(rgb)
        let rotated = rotatedIndex(x, y, w, h, rotation)
        let dest = adjust.mirrored ? rotated + width - 1 - 2 * (rotated % width) : rotated
        for c in 0..<3 {
          let value = UInt16(min(1, max(0, pixel[c])) * white + 0.5)
          output[dest * 3 + c] = levels?[Int(value)] ?? value
        }
      }
    }
    try finish(&output, width: width, height: height, scale: scale, adjust: adjust)
    let dpi = scale == 1 ? image.dpi : nil
    return Raster(
      width: width, height: height, pixels: output,
      dpi: rotation.isMultiple(of: 2) ? dpi : dpi?.transposed)
  }

  private static func conversionTable(_ strip: Strip, area: CGRect, adjust: Adjust) throws
    -> [[Double]]
  {
    guard adjust.usesStripBalance else { return try curves(strip.image, area, adjust) }
    let balance = try strip.balance ?? FilmBalance.measure(strip)
    return try balance.curves(strip.image, area: area, edit: adjust)
  }

  private static func rotatedIndex(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ rotation: Int) -> Int {
    switch rotation {
    case 1: x * h + h - 1 - y
    case 2: (h - 1 - y) * w + w - 1 - x
    case 3: (w - 1 - x) * h + y
    default: y * w + x
    }
  }

  private static func levelTable(_ adjust: Adjust) -> [UInt16]? {
    guard adjust.blackPoint != 0 || adjust.whitePoint != white || adjust.midtone != 1 else {
      return nil
    }
    let range = adjust.whitePoint - adjust.blackPoint
    let exponent = 1 / adjust.midtone
    return (0...65535).map { value in
      let unit = min(1, max(0, (Double(value) - adjust.blackPoint) / range))
      return UInt16(pow(unit, exponent) * white + 0.5)
    }
  }

  // Read the ungraded strip. A clipped 5×5 median resists single-pixel dust at the selected point.
  static func sampleFilmBase(_ image: Raster, at point: CGPoint) throws -> FilmBase {
    guard image.hasValidDimensions, point.x >= 0, point.y >= 0,
      point.x < CGFloat(image.width), point.y < CGFloat(image.height)
    else { throw CocoaError(.fileReadCorruptFile) }
    let x = Int(point.x)
    let y = Int(point.y)
    var channels = [[UInt16]](repeating: [], count: 3)
    for row in max(0, y - 2)...min(image.height - 1, y + 2) {
      for column in max(0, x - 2)...min(image.width - 1, x + 2) {
        let i = (row * image.width + column) * 3
        for c in 0..<3 { channels[c].append(image.pixels[i + c]) }
      }
    }
    let rgb = channels.map { $0.sorted()[$0.count / 2] }
    let sample = FilmBase(red: rgb[0], green: rgb[1], blue: rgb[2])
    guard sample.isValid else { throw CocoaError(.fileReadCorruptFile) }
    return sample
  }

  // Sample in scanner coordinates so proof and export use identical film references.
  private static func sample(_ image: Raster, _ rect: CGRect, base: Bool) throws -> [[Double]] {
    let step = max(1, Int(sqrt(rect.width * rect.height / 24000)))
    var channels = [[Double]](repeating: [], count: 3)
    for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: step) {
      try Task.checkCancellation()
      for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: step) {
        let i = (y * image.width + x) * 3
        let r = Double(image.pixels[i])
        let g = Double(image.pixels[i + 1])
        let b = Double(image.pixels[i + 2])
        if min(r, g, b) < 8 || min(r, g, b) > white * 0.93 { continue }
        if base && !(r > 1.16 * g && g > 1.05 * b && r < white * 0.985) { continue }
        channels[0].append(r)
        channels[1].append(g)
        channels[2].append(b)
      }
    }
    return channels.map { $0.sorted() }
  }

  private static func quantile(_ sorted: [Double], _ q: Double) -> Double {
    guard !sorted.isEmpty else { return white }
    return sorted[Int((Double(sorted.count - 1) * q).rounded())]
  }

  private static func curves(_ image: Raster, _ area: CGRect, _ a: Adjust) throws -> [[Double]] {
    let exponent = max(0.05, a.gamma)
    if !a.negative {
      let direct = (0...65535).map { pow(Double($0) / white, exponent) }
      return [direct, direct, direct]
    }
    let manual = a.filmBase.map { RGB(Double($0.red), Double($0.green), Double($0.blue)) }
    let strip =
      manual == nil && !a.monochrome
      ? try sample(image, CGRect(x: 0, y: 0, width: image.width, height: image.height), base: true)
      : [[], [], []]
    let inset = area.insetBy(dx: floor(area.width * 0.035), dy: floor(area.height * 0.035))
    let frame = try sample(image, inset, base: false)
    var clear = RGB.zero
    var range = RGB.zero
    var middle = RGB.zero
    for c in 0..<3 {
      let floorValue = quantile(frame[c], 0.005)
      let shadow = quantile(frame[c], 0.995)
      let mask = strip[c].count > 100 ? quantile(strip[c], 0.94) : shadow
      // Allow for fog and differing frame exposures without stretching a flat channel.
      clear[c] = manual?[c] ?? min(shadow * 1.035, max(shadow * 0.97, mask))
      range[c] = max(0.32, log(clear[c] / floorValue))
      middle[c] = log(clear[c] / quantile(frame[c], 0.5)) / range[c]
    }
    let median = min(0.75, max(0.18, middle.sum() / 3))
    let pivot = 0.5 + 0.52 * (median - 0.5)
    let slope = 6.3 * sqrt(exponent)
    let toe = 1 / (1 + exp(slope * 0.5))
    return try (0..<3).map { c in
      try Task.checkCancellation()
      let correction = min(0.055, max(-0.055, middle[c] - median)) * 0.68
      return (0...65535).map { value in
        let density = log(clear[c] / max(1, Double(value))) / range[c]
        // Anchor both endpoints as we lift dark frames or neutralize midtones.
        let t = density + (0.5 - pivot - correction) * max(0, 4 * density * (1 - density))
        let sigmoid = 1 / (1 + exp((0.5 - t) * slope))
        return 0.025 + 0.95 * (sigmoid - toe) / (1 - 2 * toe)
      }
    }
  }

  private struct Grade {
    let a: Adjust
    let gain: Double
    let bias: RGB
    init(_ a: Adjust) {
      self.a = a
      gain = pow(2, a.exposure / 2.2)
      bias = RGB(-a.cyan, -a.magenta, -a.yellow) * 0.26
    }

    func apply(_ rgb: RGB) -> RGB {
      let luma = rgb.x * 0.2126 + rgb.y * 0.7152 + rgb.z * 0.0722
      let y = min(1, max(0, luma))
      let weight =
        switch a.zone {
        case 1: max(0, 1 - 2 * y)
        case 2: 4 * y * (1 - y)
        case 3: max(0, 2 * y - 1)
        default: 1.0
        }
      if a.monochrome {
        let tone = ((luma - 0.5) * a.contrast + 0.5) * gain
        return RGB(repeating: luma + (tone - luma) * weight)
      }
      let color = (rgb - luma) * (a.saturation * (a.negative ? 1.32 : 1)) + luma
      let adjusted = ((color - 0.5) * a.contrast + 0.5) * gain + bias
      return rgb + (adjusted - rgb) * weight
    }
  }

}

extension ColorEngine {
  static func finish(
    _ output: inout [UInt16], width: Int, height: Int, scale: Double, adjust: Adjust
  ) throws {
    if adjust.dust {
      output = try removeSpots(Raster(width: width, height: height, pixels: output)).pixels
    }
    if adjust.sharpness > 0 {
      let radius = max(1, Int((Double(adjust.radius) * scale).rounded()))
      let threshold = adjust.grainAware == true ? grainFloor(output, width: width) : nil
      try sharpen(
        &output, size: (width, height), radius: radius,
        amount: adjust.sharpness, threshold: threshold)
    }
  }

  // Median second difference estimates grain without counting smooth gradients as noise.
  // Keep a modest floor on exceptionally flat frames and clamp for highly textured scenes.
  private static func grainFloor(_ pixels: [UInt16], width: Int) -> Double {
    var samples: [Int] = []
    let count = pixels.count / 3
    for i in stride(from: 1, to: count - 1, by: max(1, count / 24000)) {
      guard i % width > 0, i % width < width - 1 else { continue }
      let j = i * 3 + 1
      samples.append(abs(2 * Int(pixels[j]) - Int(pixels[j - 3]) - Int(pixels[j + 3])))
    }
    let median = samples.isEmpty ? 0 : samples.sorted()[samples.count / 2]
    return Double(min(4000, max(1200, median * 2))) * 256
  }

  // Opposite samples agree around an isolated grain, diverge across a real edge.
  private static func edgeWeight(
    _ rows: [Int], size: (Int, Int), at point: (Int, Int), radius: Int, floor: Double
  ) -> Double {
    let (width, height) = size
    let (x, y) = point
    let diameter = 2 * radius + 1
    let center = y % diameter * width
    let above = max(0, y - radius) % diameter * width
    let below = min(height - 1, y + radius) % diameter * width
    let dx = abs(rows[center + min(width - 1, x + radius)] - rows[center + max(0, x - radius)])
    let dy = abs(rows[below + x] - rows[above + x])
    let weight = min(1, max(0, (Double(max(dx, dy)) / floor - 1) / 2))
    return weight * weight * (3 - 2 * weight)
  }

  // An unsharp mask on luma preserves channel differences. Keep just the unmodified
  // rows inside the moving box, so even large scans need no second full-size image.
  private static func sharpen(
    _ pixels: inout [UInt16], size: (Int, Int),
    radius: Int, amount: Double, threshold: Double?
  ) throws {
    let (width, height) = size
    let diameter = 2 * radius + 1
    var rows = [Int](repeating: 0, count: width * diameter)
    var columns = [Int](repeating: 0, count: width)
    for incoming in 0..<(height + radius) {
      if incoming % 32 == 0 { try Task.checkCancellation() }
      let slot = incoming % diameter * width
      for x in 0..<width {
        var value = 0
        if incoming < height {
          let i = 3 * (incoming * width + x)
          value = 54 * Int(pixels[i]) + 183 * Int(pixels[i + 1]) + 19 * Int(pixels[i + 2])
        }
        columns[x] += value - rows[slot + x]
        rows[slot + x] = value
      }
      let y = incoming - radius
      guard y >= 0 else { continue }
      let countY = min(height, incoming + 1) - max(0, y - radius)
      let center = (y % diameter) * width
      var sum = columns.prefix(radius).reduce(0, +)
      for x in 0..<width {
        if x + radius < width { sum += columns[x + radius] }
        if x > radius { sum -= columns[x - radius - 1] }
        let countX = min(width, x + radius + 1) - max(0, x - radius)
        let blur = Double(sum) / Double(countX * countY)
        let detail = Double(rows[center + x]) - blur
        let weight =
          threshold.map {
            edgeWeight(rows, size: (width, height), at: (x, y), radius: radius, floor: $0)
          } ?? 1
        let delta = Int((detail * amount * weight / 256).rounded())
        let i = 3 * (y * width + x)
        for c in 0..<3 { pixels[i + c] = UInt16(clamping: Int(pixels[i + c]) + delta) }
      }
    }
  }

  // Only suppress isolated luminance outliers surrounded by a smooth neighborhood.
  private static func removeSpots(_ image: Raster) throws -> Raster {
    guard image.width >= 3, image.height >= 3 else { return image }
    let stride = 3 * image.width
    let offsets = [-stride - 3, -stride, -stride + 3, -3, 3, stride - 3, stride, stride + 3]
    let src = image.pixels
    var result = src
    for y in 1..<(image.height - 1) {
      if y % 32 == 0 { try Task.checkCancellation() }
      for x in 1..<(image.width - 1) {
        let i = stride * y + x * 3
        let green = Int(src[i + 1])
        if abs(green - Int(src[i - 2])) < 8000 { continue }
        var low = 65535
        var high = 0
        for offset in offsets {
          let g = Int(src[i + 1 + offset])
          low = min(low, g)
          high = max(high, g)
        }
        guard high - low < 7000, green < low - 8000 || green > high + 8000 else { continue }
        for c in 0..<3 {
          result[i + c] = UInt16(offsets.reduce(0) { $0 + Int(src[i + c + $1]) } / 8)
        }
      }
    }
    return Raster(width: image.width, height: image.height, pixels: result)
  }
}

// Integrate the footprint of a print pixel after applying the film curves.
// Integer overlaps include fractional boundary pixels without crossing a crop.
private struct AreaSampler {
  private struct Span {
    let start: Int
    let end: Int
    let step: Int
    let pixels: Range<Int>

    init(_ index: Int, start origin: Int, extent: Int, count: Int) {
      step = count
      start = origin * count + index * extent
      end = start + extent
      pixels = (start / count)..<((end - 1) / count + 1)
    }

    func weight(_ index: Int) -> Double {
      Double(min(end, (index + 1) * step) - max(start, index * step))
    }
  }

  private let columns: [Span]
  private let rows: [Span]
  private let factor: Double

  init(area: CGRect, width: Int, height: Int) {
    columns = (0..<width).map {
      Span($0, start: Int(area.minX), extent: Int(area.width), count: width)
    }
    rows = (0..<height).map {
      Span($0, start: Int(area.minY), extent: Int(area.height), count: height)
    }
    factor = 1 / (area.width * area.height)
  }

  func read(_ image: Raster, _ table: [[Double]], _ x: Int, _ y: Int) -> RGB {
    let column = columns[x]
    let row = rows[y]
    var total = RGB.zero
    for v in row.pixels {
      var line = RGB.zero
      for u in column.pixels {
        let i = (v * image.width + u) * 3
        line += mappedRGB(image, table, at: i) * column.weight(u)
      }
      total += line * row.weight(v)
    }
    return total * factor
  }
}
