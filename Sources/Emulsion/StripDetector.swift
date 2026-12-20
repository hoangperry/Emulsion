import Foundation

enum StripDetector {
  static func detect(_ input: Raster, format: FilmFormat = .standard) -> Strip {
    let bounds = CGRect(x: 0, y: 0, width: input.width, height: input.height)
    let fallback = Strip(image: input, frames: [Frame(rect: bounds)])
    guard input.hasValidDimensions, !format.isSheet, !Task.isCancelled else { return fallback }
    let horizontal = input.width > input.height
    let width = min(input.width, input.height)
    let length = max(input.width, input.height)
    // Two frames with bed margins can be as wide as a single 3:2 photograph.
    // In that range, require visible margins and room for two exposures.
    guard width >= 40, length > width * 4 / 3,
      let film = estimate(input, width, length, horizontal),
      format != .standard || length > width * 5 / 3
        || (film.width < 0.9 * Double(width) && Double(length) >= 1.8 * film.width)
    else { return singleExposure(input, format: format) ?? fallback }
    let geometry = RollGeometry(
      format: format, width: film.width, horizontal: horizontal, dpi: input.dpi)
    let radius = geometry.radius
    let center = Int(film.center.rounded())
    guard center >= radius, center + radius <= width else { return fallback }
    let span = (center - radius)..<(center + radius)
    let angle = horizontal ? -film.slope : film.slope
    let slope = abs(angle) * Double(length) < 0.5 ? 0 : angle
    let image = rotate(input, slope)
    guard !Task.isCancelled else { return fallback }
    let rows = exposures(image, span, length, horizontal, film.width, geometry: geometry)
    let half = format == .standard && isHalfFrame(rows, diameter: film.width)
    guard rows.count >= 2, half || geometry.matches(rows, length: length) else {
      return singleExposure(input, format: format) ?? fallback
    }
    let margin = Int(ceil(abs(film.slope) * Double(radius + abs(center - width / 2))))
    let pitch = half ? film.width * 0.5 : geometry.exposure
    let typical = frameLength(rows, valid: margin..<(length - margin), diameter: pitch)
    let frames = rows.map { interval in
      let row = interval.clamped(to: margin..<(length - margin))
      let rect =
        horizontal
        ? CGRect(x: row.lowerBound, y: span.lowerBound, width: row.count, height: span.count)
        : CGRect(x: span.lowerBound, y: row.lowerBound, width: span.count, height: row.count)
      let touchesEdge = row.lowerBound == margin || row.upperBound == length - margin
      let truncated = touchesEdge && typical - row.count > max(2, typical / 100)
      return Frame(rect: rect, partial: truncated || Double(row.count) < pitch * 0.91)
    }
    let clipped = FlatField.hasClippedBase(image, rows: rows, span: span, horizontal: horizontal)
    let low = frames.contains { hasClippedShadows(image, rect: $0.rect) }
    if let balanced = FlatField.compensate(
      image, rows: rows, span: span, horizontal: horizontal, slope: film.slope)
    {
      return Strip(
        image: balanced, frames: frames, corrected: true, clippedBase: clipped, clippedShadows: low,
        deskewSlope: slope)
    }
    return Strip(
      image: image, frames: frames, clippedBase: clipped, clippedShadows: low, deskewSlope: slope)
  }

  private static func isHalfFrame(_ rows: [Range<Int>], diameter: Double) -> Bool {
    let halves = rows.filter { (0.43...0.60).contains(Double($0.count) / diameter) }
    return halves.count >= 2 && halves.count >= rows.count - 1
      && !rows.contains(where: { Double($0.count) > diameter * 0.60 })
  }

  // Prefer both boundaries. If a tightly cropped pair runs off both ends,
  // the longer plausible exposure provides a lower bound on full length.
  private static func frameLength(
    _ rows: [Range<Int>], valid: Range<Int>, diameter: Double
  ) -> Int {
    let plausible = rows.filter { (0.91...1.2).contains(Double($0.count) / diameter) }
    let interior = plausible.filter {
      $0.lowerBound > valid.lowerBound && $0.upperBound < valid.upperBound
    }.map(\.count).sorted()
    return interior.isEmpty ? plausible.map(\.count).max() ?? 0 : interior[interior.count / 2]
  }

  // Check the scan before flat-field correction and before negative inversion.
  // Ignore dust-sized black spots, but flag a channel near zero over 1% of a frame.
  private static func hasClippedShadows(_ image: Raster, rect: CGRect) -> Bool {
    let step = max(1, Int(max(rect.width, rect.height)) / 120)
    var low = SIMD3<Int>.zero
    var count = 0
    for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: step) {
      for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: step) {
        let offset = 3 * (y * image.width + x)
        for c in 0..<3 where image.pixels[offset + c] <= 16 { low[c] += 1 }
        count += 1
      }
    }
    return low.max() * 100 > count
  }

  private struct Edge {
    let position: Double
    let center: Double
    let width: Double
  }

  private struct Film {
    let center: Double
    let width: Double
    let slope: Double
  }

  private static func estimate(_ image: Raster, _ width: Int, _ length: Int, _ horizontal: Bool)
    -> Film?
  {
    var edges: [Edge] = []
    for v in stride(from: 0, to: length, by: max(1, length / 240)) {
      // A narrow scratch in the white bed must not become the edge of the strip.
      func edge(from start: Int, by step: Int) -> Int? {
        let minimum = max(3, width / 200)
        var run = 0
        for u in stride(from: start, to: step > 0 ? width : -1, by: step) {
          let i = 3 * (horizontal ? u * image.width + v : v * image.width + u)
          let red = image.pixels[i] < 55000
          let green = image.pixels[i + 1] < 55000
          let blue = image.pixels[i + 2] < 55000
          // Two channels suffice when one clips at the scanner's white point.
          let film = green ? (red || blue) : (red && blue)
          run = film ? run + 1 : 0
          if run == minimum { return u - (run - 1) * step }
        }
        return nil
      }
      guard let left = edge(from: 0, by: 1),
        let right = edge(from: width - 1, by: -1), right - left > width / 4
      else { continue }
      edges.append(
        Edge(
          position: Double(v), center: Double(left + right + 1) / 2, width: Double(right - left + 1)
        ))
    }
    guard edges.count > 24 else { return nil }
    let diameter = edges.map(\.width).sorted()[edges.count / 2]
    let sample = edges.filter { abs($0.width - diameter) < diameter * 0.025 }
    guard sample.count >= edges.count / 2 else { return nil }
    // Median slopes between distant pairs reject dust and clipped strip ends.
    let half = sample.count / 2
    let slopes = (0..<half).map { i -> Double in
      let a = sample[i]
      let b = sample[i + half]
      return (b.center - a.center) / (b.position - a.position)
    }
    let slope = slopes.sorted()[half / 2]
    guard abs(slope) <= 0.25 else { return nil }
    let centers = sample.map { $0.center - slope * ($0.position - Double(length) / 2) }
    let center = centers.sorted()[sample.count / 2]
    let cosine = 1 / sqrt(1 + slope * slope)
    let mid = Double(width) / 2
    return Film(center: mid + (center - mid) * cosine, width: diameter * cosine, slope: slope)
  }

  private static func exposures(
    _ image: Raster, _ span: Range<Int>, _ length: Int,
    _ horizontal: Bool, _ diameter: Double, geometry: RollGeometry? = nil
  ) -> [Range<Int>] {
    let columns = Array(
      stride(from: span.lowerBound, to: span.upperBound, by: max(1, span.count / 80)))
    func light(_ u: Int, _ v: Int) -> Int {
      let i = 3 * (horizontal ? u * image.width + v : v * image.width + u)
      return Int(image.pixels[i]) + Int(image.pixels[i + 1]) + Int(image.pixels[i + 2])
    }
    let means = (0..<length).map { v in
      columns.reduce(0) { $0 + light($1, v) } / columns.count
    }
    let film = means.indices.filter { means[$0] < 61000 * 3 }
    guard film.count > length / 3 else { return [] }
    // Model the clear film separately per column to tolerate uneven scanner illumination.
    // A tightly cropped pair of panoramas can have less than 1% clear stock.
    // Exclude the end rows where deskew interpolation mixes film and white bed.
    let narrow = geometry?.requiresPitchCheck == true
    let trim = narrow ? min(film.count / 10, max(3, Int(diameter * 0.02))) : 0
    let visible = film.dropFirst(trim).dropLast(trim).sorted { means[$0] > means[$1] }
    let clear = visible.dropFirst(visible.count / (narrow ? 700 : 200))
      .prefix(max(1, visible.count / (narrow ? 180 : 40)))
    let base = columns.map { u in clear.map { light(u, $0) }.sorted()[clear.count / 2] }
    let total = base.reduce(0, +)
    // Adapt to thin negatives. Cap each sample's vote so a few dusty pixels
    // cannot bridge a narrow gap. Brighter material is the clear film leader.
    let typical = means[visible[visible.count / 2]] * columns.count
    let threshold = max(total / 100, min(total * 3 / 100, (total - typical) / 3))
    let cap = threshold * 5 / columns.count
    func occupied(_ v: Int, limit: Int) -> Bool {
      var deviation = 0
      for i in columns.indices {
        deviation += min(cap, max(0, base[i] - light(columns[i], v)))
        if deviation > limit { return true }
      }
      return false
    }
    let mask = means.indices.map { occupied($0, limit: threshold) }
    let first = intervals(mask, diameter: diameter)
    // A tilted strip walks across the scanner's illumination gradient. Retry only
    // merged exposures, leaving low-contrast frames elsewhere untouched.
    return first.flatMap { region -> [Range<Int>] in
      let exposure = geometry?.exposure ?? diameter
      guard Double(region.count) > exposure * 1.5 else { return [region] }
      let margin = Int(exposure * 0.60)
      let revised = region.map { row in
        if row < region.lowerBound + margin || row >= region.upperBound - margin { return true }
        return occupied(row, limit: threshold * 2)
      }
      let parts = intervals(revised, diameter: diameter)
      guard parts.count > 1, parts.allSatisfy({ Double($0.count) > exposure * 0.72 }) else {
        return [region]
      }
      return parts.map { (region.lowerBound + $0.lowerBound)..<(region.lowerBound + $0.upperBound) }
    }
  }

  private static func intervals(_ occupied: [Bool], diameter: Double) -> [Range<Int>] {
    let length = occupied.count
    let gap = max(2, Int(diameter * 0.009))
    let inset = max(1, Int(diameter * 0.005))
    var start = 0
    var end = 0
    var result: [Range<Int>] = []
    for v in 0...(length + gap) {
      if v < length && occupied[v] {
        if end <= start { start = v }
        end = v + 1
      } else if end > start && v + 1 - end >= gap {
        if Double(end - start) > diameter * 0.16 {
          let lower = start == 0 ? 0 : start + inset
          let upper = end == length ? end : end - inset
          result.append(lower..<upper)
        }
        start = end
      }
    }
    return result
  }

  private static func rotate(_ image: Raster, _ slope: Double) -> Raster {
    guard abs(slope) * Double(max(image.width, image.height)) >= 0.5 else { return image }
    let cosine = 1 / sqrt(1 + slope * slope)
    let sine = slope * cosine
    let w = image.width
    let h = image.height
    let cx = Double(w - 1) / 2
    let cy = Double(h - 1) / 2
    var pixels = [UInt16](repeating: .max, count: image.pixels.count)
    RasterRows.update(&pixels, width: w, rows: 0..<h) { y, row in
      let dx = cx + sine * (Double(y) - cy)
      let dy = cy + cosine * (Double(y) - cy)
      for x in 0..<w {
        let u = dx + cosine * (Double(x) - cx)
        let v = dy - sine * (Double(x) - cx)
        guard u >= 0, v >= 0, u < Double(w - 1), v < Double(h - 1) else { continue }
        let i = (Int(v) * w + Int(u)) * 3
        let fx = u - Double(Int(u))
        let fy = v - Double(Int(v))
        for c in 0..<3 {
          let a = i + c
          let b = a + w * 3
          let top = Double(image.pixels[a]) * (1 - fx) + Double(image.pixels[a + 3]) * fx
          let bottom = Double(image.pixels[b]) * (1 - fx) + Double(image.pixels[b + 3]) * fx
          row[x * 3 + c] = UInt16(top * (1 - fy) + bottom * fy + 0.5)
        }
      }
    }
    return Raster(width: w, height: h, pixels: pixels, dpi: image.dpi)
  }
}

enum RasterRows {
  static func update(
    _ pixels: inout [UInt16], width: Int, rows: Range<Int>,
    body: @Sendable (Int, UnsafeMutableBufferPointer<UInt16>) -> Void
  ) {
    let rowSize = width * 3
    let workers = min(8, max(1, ProcessInfo.processInfo.activeProcessorCount))
    let batch = max(1, 4_000_000 / width)
    pixels.withUnsafeMutableBufferPointer { buffer in
      // concurrentPerform joins before the borrow ends. Each worker owns
      // disjoint complete rows and never sees the rest of the raster.
      nonisolated(unsafe) let storage = buffer
      for first in stride(from: rows.lowerBound, to: rows.upperBound, by: batch) {
        guard !Task.isCancelled else { return }
        let count = min(batch, rows.upperBound - first)
        let chunks = min(workers, max(1, count * width / 150_000))
        DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
          let start = first + count * chunk / chunks
          let end = first + count * (chunk + 1) / chunks
          for y in start..<end {
            let range = (y * rowSize)..<((y + 1) * rowSize)
            body(y, UnsafeMutableBufferPointer(rebasing: storage[range]))
          }
        }
      }
    }
  }
}

extension StripDetector {
  /// A 38 mm square scan can be slightly wider than it is tall in either direction.
  /// Establish the transport axis from two tracks of regularly spaced holes.
  private static func singleExposure(_ image: Raster, format: FilmFormat) -> Strip? {
    guard format.is35mm, min(image.width, image.height) >= 72 else { return nil }
    let ratio = format == .panorama ? 1.6...2.4 : 0.41...1.42
    for horizontal in [true, false] {
      let length = horizontal ? image.width : image.height
      let width = horizontal ? image.height : image.width
      guard !Task.isCancelled,
        let film = estimate(image, width, length, horizontal),
        ratio.contains(Double(length) / film.width),
        hasRails(image, film: film, horizontal: horizontal)
      else { continue }
      let center = Int(film.center.rounded())
      let radius = Int(film.width * 0.333)
      guard center >= radius, center + radius <= width else { continue }
      let span = (center - radius)..<(center + radius)
      let slope = horizontal ? -film.slope : film.slope
      let deskewed = rotate(image, slope)
      let rows = exposures(deskewed, span, length, horizontal, film.width)
      let minimum = Double(length) * 0.65
      let observed = rows.first { Double($0.count) >= minimum && $0.contains(length / 2) }
      let half = Double(length) / film.width < 0.75
      let target =
        format == .panorama ? format.aperture.width / format.filmWidth : (half ? 0.50 : 1.02)
      let inset = max(
        Int(Double(length) * 0.035), (length - Int(film.width * target)) / 2)
      let aperture = observed ?? inset..<(length - inset)
      let left = max(0, Int(floor(film.center - film.width / 2)))
      let right = min(width, Int(ceil(film.center + film.width / 2)))
      func box(_ along: Range<Int>, _ across: Range<Int>) -> CGRect {
        let x = horizontal ? along : across
        let y = horizontal ? across : along
        return CGRect(x: x.lowerBound, y: y.lowerBound, width: x.count, height: y.count)
      }
      let rect = box(aperture, span)
      // Do not include another picture if the requested region runs beyond a gap.
      let pad = max(1, Int((film.width * 0.041).rounded()))
      let extent = max(0, aperture.lowerBound - pad)..<min(length, aperture.upperBound + pad)
      let outer = box(extent, left..<right)
      return Strip(
        image: deskewed, frames: [Frame(rect: rect)],
        clippedShadows: hasClippedShadows(deskewed, rect: rect),
        deskewSlope: slope, singleHorizontal: horizontal, singleBorder: outer)
    }
    return nil
  }

  private static func hasRails(_ image: Raster, film: Film, horizontal: Bool) -> Bool {
    let length = horizontal ? image.width : image.height
    let width = horizontal ? image.height : image.width
    let pitch = film.width * 4.75 / 35
    let cosine = 1 / sqrt(1 + film.slope * film.slope)
    let mid = Double(width) / 2
    let center = mid + (film.center - mid) / cosine
    for side in [-1.0, 1.0] {
      let rail = center + side * film.width * 0.406 / cosine
      var starts: [Int] = []
      var open = false
      var bright = 0
      for v in stride(from: 0, to: length, by: max(1, length / 320)) {
        let u = Int(rail + (Double(v) - Double(length) / 2) * film.slope)
        guard (0..<width).contains(u) else { return false }
        let i = 3 * (horizontal ? u * image.width + v : v * image.width + u)
        let light = min(image.pixels[i + 1], image.pixels[i + 2]) >= 48000
        if light && !open { starts.append(v) }
        if light { bright += 1 }
        open = light
      }
      let gaps = zip(starts, starts.dropFirst()).filter { a, b in
        (0.78...1.22).contains(Double(b - a) * cosine / pitch)
      }
      let ratio = Double(bright * max(1, length / 320)) / Double(length)
      guard (0.20...0.65).contains(ratio),
        gaps.count >= max(2, Int(Double(length) / pitch * 0.60))
      else { return false }
    }
    return true
  }
}
