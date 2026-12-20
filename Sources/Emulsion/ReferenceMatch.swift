import Foundation

enum ReferenceMatch {
  private typealias RGB = SIMD3<Double>
  private static let side = 40
  private static let center = Double(side - 1) / 2
  private static let interior = 5..<(side - 5)

  private enum Failure: LocalizedError {
    case mismatch
    var errorDescription: String? {
      tr(
        "Ảnh mẫu thiếu chi tiết hoặc không khớp. Hãy chọn bản quét của cùng khung phim.",
        "The reference lacks detail or doesn’t match. Choose a scan of the same frame.")
    }
  }

  static func fit(
    _ strip: Strip, frame: Frame, adjust: Adjust, reference: Raster
  ) throws -> Adjust {
    try Task.checkCancellation()
    guard reference.hasValidDimensions, adjust.isValid else {
      throw CocoaError(.fileReadCorruptFile)
    }
    // Always measure before grading. Reapplying a reference must not accumulate drift.
    let base = Adjust(
      gamma: adjust.gamma, negative: adjust.negative,
      monochrome: adjust.monochrome, filmBase: adjust.filmBase)
    let preview = try ColorEngine.render(strip, frame: frame, adjust: base, maxSide: 600)
    let source = try grid(preview)
    let target = try grid(reference)
    let match = try align(source, target)
    // Require evidence from the details even for perfectly correlated luminance.
    guard match.score >= 0.68 else { throw Failure.mismatch }
    let oriented = orient(source, match.orientation)
    var left = [RGB]()
    var right = [RGB]()
    for y in interior {
      for x in interior {
        left.append(match.sample(oriented, x, y))
        right.append(target[y * side + x])
      }
    }
    var result = try grade(left, right, base: base)
    result.turns = match.orientation % 4
    result.mirrored = match.orientation >= 4
    result.fullBorder = adjust.fullBorder
    result.whiteFrame = adjust.whiteFrame
    result.dust = adjust.dust
    result.sharpness = adjust.sharpness
    result.radius = adjust.radius
    result.grainAware = adjust.grainAware
    return result
  }

  private static func light(_ color: RGB) -> Double {
    color.x * 0.2126 + color.y * 0.7152 + color.z * 0.0722
  }

  // Sample each cell at 6×6 locations, keeping the work bounded for full-resolution scans.
  private static func grid(_ image: Raster) throws -> [RGB] {
    guard min(image.width, image.height) >= 16 else { throw Failure.mismatch }
    let n = side * 6
    let columns = (0..<n).map { Int((Double($0) + 0.5) * Double(image.width) / Double(n)) }
    var cells = [RGB](repeating: .zero, count: side * side)
    for y in 0..<n {
      try Task.checkCancellation()
      let row = Int((Double(y) + 0.5) * Double(image.height) / Double(n)) * image.width
      for x in 0..<n {
        let i = 3 * (row + columns[x])
        cells[y / 6 * side + x / 6] += RGB(
          Double(image.pixels[i]), Double(image.pixels[i + 1]),
          Double(image.pixels[i + 2]))
      }
    }
    return cells.map { $0 / (36 * 65535) }
  }

  private static func orient(_ grid: [RGB], _ orientation: Int) -> [RGB] {
    grid.indices.map { i in
      let x = orientation >= 4 ? side - 1 - i % side : i % side
      let y = i / side
      let index =
        switch orientation % 4 {
        case 1: (side - 1 - x) * side + y
        case 2: (side - 1 - y) * side + side - 1 - x
        case 3: x * side + side - 1 - y
        default: y * side + x
        }
      return grid[index]
    }
  }

  private struct Match {
    var orientation = 0
    var scale = 1.0
    var dx = 0.0, dy = 0.0
    var stretch = 0.0
    var score = -1.0

    func sample(_ grid: [RGB], _ x: Int, _ y: Int) -> RGB {
      let u = min(Double(side - 1), max(0, (Double(x) - center) * (scale + stretch) + center + dx))
      let v = min(Double(side - 1), max(0, (Double(y) - center) * (scale - stretch) + center + dy))
      let ix = min(side - 2, Int(u))
      let iy = min(side - 2, Int(v))
      let i = iy * side + ix
      let fx = u - Double(ix)
      let fy = v - Double(iy)
      let top = grid[i] * (1 - fx) + grid[i + 1] * fx
      let bottom = grid[i + side] * (1 - fx) + grid[i + side + 1] * fx
      return top * (1 - fy) + bottom * fy
    }
  }

  // A similar skyline alone is not a match. Compare both luminance and adjacent differences.
  private static func score(_ source: [Double], _ target: [Double], _ match: Match) -> Double {
    let xs = interior.map {
      Int(((Double($0) - center) * match.scale + center + match.dx).rounded())
    }
    var tone = Correlation()
    var detail = Correlation()
    var previous = [Double](repeating: 0, count: interior.count)
    for y in interior {
      let row = Int(((Double(y) - center) * match.scale + center + match.dy).rounded()) * side
      var last = 0.0
      for x in xs.indices {
        let i = y * side + x + interior.lowerBound
        let value = source[row + xs[x]]
        tone.add(value, target[i])
        if x > 0 { detail.add(value - last, target[i] - target[i - 1]) }
        if y > interior.lowerBound { detail.add(value - previous[x], target[i] - target[i - side]) }
        previous[x] = value
        last = value
      }
    }
    return 0.64 * tone.value + 0.36 * detail.value
  }

  private static func align(_ source: [RGB], _ target: [RGB]) throws -> Match {
    let goal = target.map(light)
    var best = Match()
    for orientation in 0..<8 {
      let candidate = orient(source, orientation).map(light)
      for scale in [1.0, 0.95, 1.05, 0.9, 1.1] {
        try Task.checkCancellation()
        for y in -2...2 {
          for x in -2...2 {
            var fit = Match(orientation: orientation, scale: scale, dx: Double(x), dy: Double(y))
            fit.score = score(candidate, goal, fit)
            if fit.score > best.score { best = fit }
          }
        }
      }
    }
    return try refine(orient(source, best.orientation), goal, best)
  }

  // The scanners can trim different amounts from each edge. Refine below one grid
  // cell for grading only, without resampling the output or changing its crop.
  private static func refine(_ source: [RGB], _ target: [Double], _ coarse: Match) throws -> Match {
    var best = coarse
    var aligned = [Double](repeating: 0, count: side * side)
    for factor in [1.0, 0.5, 0.25] {
      try Task.checkCancellation()
      let adjustments: [(WritableKeyPath<Match, Double>, Double)] = [
        (\.dx, 0.5), (\.dy, 0.5), (\.scale, 0.025), (\.stretch, 0.025),
      ]
      for (key, step) in adjustments {
        let start = best
        for sign in [-1.0, 1.0] {
          var candidate = start
          candidate[keyPath: key] += sign * step * factor
          for y in interior {
            for x in interior {
              aligned[y * side + x] = light(candidate.sample(source, x, y))
            }
          }
          candidate.score = score(aligned, target, Match())
          if candidate.score > best.score { best = candidate }
        }
      }
    }
    return best
  }

  private static func trimmed(_ values: [RGB]) -> RGB {
    let cut = values.count / 20
    var result = RGB.zero
    for c in 0..<3 {
      let sorted = values.map { $0[c] }.sorted()
      result[c] = sorted[cut..<(values.count - cut)].reduce(0, +) / Double(values.count - 2 * cut)
    }
    return result
  }

  private static func chroma(_ values: [RGB], _ average: RGB) -> Double {
    let distances = values.map { value in
      let color = value - average
      let tint = color - light(color)
      return sqrt((tint * tint).sum())
    }.sorted()
    return distances[distances.count * 4 / 5]
  }

  // Invert the candidate midtone curve first. The remaining exposure and contrast
  // are an affine transform fitted to matching luminance percentiles, ignoring both tails.
  private static func grade(_ left: [RGB], _ right: [RGB], base: Adjust) throws -> Adjust {
    let mean = trimmed(left)
    let spread = chroma(left, mean)
    let levels = left.map(light).sorted()
    var best = base
    var error = distance(left, right, base, 1)
    for step in -6...10 {
      try Task.checkCancellation()
      let midtone = 1 + Double(step) * 0.05
      let target = right.map { RGB(pow($0.x, midtone), pow($0.y, midtone), pow($0.z, midtone)) }
      let goal = trimmed(target)
      let sorted = target.map(light).sorted()
      var xx = 0.0
      var xy = 0.0
      for k in 1..<20 {
        let i = levels.count * k / 20
        let x = levels[i] - light(mean)
        xx += x * x
        xy += x * (sorted[i] - light(goal))
      }
      let slope = max(0.35, xy / max(0.0001, xx))
      let gain = min(1.55, max(0.68, 2 * (light(goal) - slope * (light(mean) - 0.5))))
      var edit = base
      edit.midtone = midtone
      edit.exposure = 2.2 * log2(gain)
      edit.contrast = min(1.5, max(0.55, slope / gain))
      if !edit.monochrome {
        let ratio = chroma(target, goal) / (max(0.001, spread) * gain * edit.contrast)
        edit.saturation = spread > 0.012 ? min(1.65, max(0.35, ratio)) : 1
        let bias =
          ((mean - light(mean)) * (edit.saturation * gain * edit.contrast) - (goal - light(goal)))
          / 0.26
        edit.cyan = min(0.6, max(-0.6, bias.x))
        edit.magenta = min(0.6, max(-0.6, bias.y))
        edit.yellow = min(0.6, max(-0.6, bias.z))
      }
      let loss = distance(left, right, edit, gain)
      if loss < error {
        best = edit
        error = loss
      }
    }
    return best
  }

  private static func distance(_ left: [RGB], _ right: [RGB], _ edit: Adjust, _ gain: Double)
    -> Double
  {
    let bias = RGB(edit.cyan, edit.magenta, edit.yellow) * 0.26
    var loss = 0.0
    for i in left.indices {
      let y = light(left[i])
      let color = (left[i] - y) * edit.saturation + y
      let value = ((color - 0.5) * edit.contrast + 0.5) * gain - bias
      for c in 0..<3 {
        let output = pow(min(1, max(0, value[c])), 1 / edit.midtone)
        loss += min(0.15, abs(output - right[i][c]))
      }
    }
    return loss / Double(left.count * 3) + 0.004 * abs(edit.midtone - 1)
  }
}

private struct Correlation {
  var x = 0.0, y = 0.0, xx = 0.0, yy = 0.0, xy = 0.0, n = 0.0
  mutating func add(_ a: Double, _ b: Double) {
    x += a
    y += b
    xx += a * a
    yy += b * b
    xy += a * b
    n += 1
  }
  var value: Double {
    let vx = xx - x * x / n
    let vy = yy - y * y / n
    guard min(vx, vy) > n * 0.000025 else { return 0 }
    return (xy - x * y / n) / sqrt(vx * vy)
  }
}
