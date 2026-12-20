import Foundation

/// Locate real film rebates on a deskewed strip. Keep half the blank gap on
/// either side of each exposure so selecting a frame never reveals its neighbors.
struct ScannedFilm {
  let exposures: [Frame]
  let orientation: Adjust

  static func available(strip: Strip, frames: [Frame], edits: [Adjust], indices: [Int]) -> Bool {
    Self(strip: strip, frames: frames, edits: edits, indices: indices) != nil
  }

  init?(
    strip: Strip, frames: [Frame], edits: [Adjust], indices: [Int], reverseStrip: Bool = false
  ) {
    guard strip.image.hasValidDimensions, strip.frames.count > 1 || strip.singleBorder != nil,
      frames.count == edits.count, (1...64).contains(indices.count),
      indices.allSatisfy({ frames.indices.contains($0) && edits[$0].negative })
    else { return nil }
    let horizontal = strip.singleHorizontal ?? (strip.image.width > strip.image.height)
    let original = strip.frames.map { Self.normalized($0.rect, horizontal) }
    var seen = Set<Int>()
    var results: [Frame] = []
    for i in indices {
      let area = Self.normalized(frames[i].rect, horizontal)
      let center = CGPoint(x: area.midX, y: area.midY)
      guard let match = original.firstIndex(where: { $0.contains(center) }),
        seen.insert(match).inserted,
        let box = strip.singleBorder.map({ Self.normalized($0, horizontal) })
          ?? Self.region(original, at: match, image: strip.image, horizontal: horizontal)
      else { return nil }
      results.append(Frame(rect: Self.normalized(box, horizontal)))
    }
    exposures = results
    orientation = Self.orientation(frames, horizontal: horizontal, reversed: reverseStrip)
  }

  // Rotate the scanner bed as one piece. An edit to one photograph must never
  // affect the direction of the edge codes or any other photograph.
  static func orientation(_ frames: [Frame], horizontal: Bool, reversed: Bool) -> Adjust {
    guard let first = frames.first, let last = frames.last else { return Adjust(negative: false) }
    let forward = normalized(first.rect, horizontal).midX <= normalized(last.rect, horizontal).midX
    return Adjust(turns: horizontal ? 0 : 3, mirrored: forward == reversed, negative: false)
  }

  private static func normalized(_ rect: CGRect, _ horizontal: Bool) -> CGRect {
    horizontal ? rect : CGRect(x: rect.minY, y: rect.minX, width: rect.height, height: rect.width)
  }

  private static func region(
    _ all: [CGRect], at i: Int, image: Raster, horizontal: Bool
  ) -> CGRect? {
    let frame = all[i]
    let length = CGFloat(max(image.width, image.height))
    let width = CGFloat(min(image.width, image.height))
    // StripDetector uses 0.333 of the measured strip width on each side of the centerline.
    let radius = (frame.height / 0.666 / 2).rounded(.down)
    let start = frame.midY - radius
    guard radius > 16, start >= 0, start + 2 * radius <= width else { return nil }
    let pad = radius * 0.07
    let previous = i > 0 ? (all[i - 1].maxX + frame.minX) / 2 : 0
    let next = i + 1 < all.count ? (all[i + 1].minX + frame.maxX) / 2 : length
    let left = max(previous.rounded(), frame.minX - pad.rounded())
    let right = min(next.rounded(), frame.maxX + pad.rounded())
    guard right > left, left >= 0, right <= length else { return nil }
    let rect = CGRect(x: left, y: start, width: right - left, height: 2 * radius)
    for side in [-1.0, 1.0] {
      let row = Int(frame.midY + side * radius * 0.825)
      guard perforated(image, range: Int(left)..<Int(right), row: row, horizontal: horizontal)
      else { return nil }
    }
    return rect
  }

  private static func perforated(_ image: Raster, range: Range<Int>, row: Int, horizontal: Bool)
    -> Bool
  {
    var holes = 0
    var light = false
    var bright = 0
    for i in 0..<128 {
      let along = range.lowerBound + range.count * i / 128
      let pixel = horizontal ? row * image.width + along : along * image.width + row
      let next = image.pixels[pixel * 3 + 1] > 50000 && image.pixels[pixel * 3 + 2] > 50000
      if next && !light { holes += 1 }
      if next { bright += 1 }
      light = next
    }
    return (3...20).contains(holes) && (20...85).contains(bright)
  }
}

extension ContactSheetLayout {
  /// Preserve a constant scale and physical orientation across the sheet.
  init(scanned sizes: [CGSize]) {
    let columns = min(8, Int(ceil(sqrt(CGFloat(sizes.count)))))
    let rows = Int(ceil(CGFloat(sizes.count) / CGFloat(columns)))
    let top: CGFloat = 322
    let rowGap: CGFloat = 78
    let available = Self.width - Self.margin * 2
    let ratios = sizes.map { $0.width / $0.height }
    let runs = stride(from: 0, to: sizes.count, by: columns).map {
      $0..<min(sizes.count, $0 + columns)
    }
    let longest = runs.map { ratios[$0].reduce(0, +) }.max() ?? 1
    let limit = (4800 - top - 220 + rowGap) / CGFloat(rows) - rowGap
    let h = min(available / longest, limit).rounded(.down)
    var photos: [CGRect] = []
    var bands: [CGRect] = []
    var y = top
    for row in runs {
      let width = h * ratios[row].reduce(0, +)
      let start = ((Self.width - width) / 2).rounded()
      var x = start
      var edge = start
      for ratio in ratios[row] {
        edge += h * ratio
        photos.append(CGRect(x: x, y: y, width: edge.rounded() - x, height: h))
        x = edge.rounded()
      }
      bands.append(CGRect(x: start, y: y, width: x - start, height: h))
      y += h + rowGap
    }
    pitch = 0
    boxes = photos
    slots = photos
    strips = bands
    height = Int(y - rowGap + 220)
  }
}
