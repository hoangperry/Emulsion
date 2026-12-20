import Foundation

/// One pass writes one RGB48 TIFF. Coordinates already include all requested film edges.
struct SmartBatch: Sendable {
  struct Plan: Sendable {
    let areas: [CGRect]
    let megabytes: Double

    init(_ areas: [CGRect], dpi: Int) {
      self.areas = areas
      let squareMM = areas.reduce(0.0) { $0 + $1.width * $1.height }
      megabytes = squareMM * pow(Double(dpi) / 25.4, 2) * 6 / 1_000_000
    }
  }

  let grouped: Plan
  let separate: Plan
  let suggestedDPI: Int?

  init(
    regions: [CGRect], stripIndices: [Int], selection: Set<Int>, dpi: Int, mount: ScanMount,
    format: FilmFormat
  ) {
    let empty = Plan([], dpi: dpi)
    guard FilmFormat.resolutions.contains(dpi), format.supports(mount),
      regions.count == stripIndices.count,
      (1...64).contains(regions.count), !selection.isEmpty,
      selection.allSatisfy(regions.indices.contains)
    else {
      grouped = empty
      separate = empty
      suggestedDPI = nil
      return
    }
    let indices = selection.sorted()
    let areas = indices.map { regions[$0] }
    func fits(_ resolution: Int) -> Bool {
      areas.allSatisfy { ScanArea.fits($0, dpi: resolution, mount: mount) }
    }
    guard fits(dpi) else {
      grouped = empty
      separate = empty
      suggestedDPI = FilmFormat.resolutions.last { $0 < dpi && fits($0) }
      return
    }
    suggestedDPI = nil
    separate = Plan(areas, dpi: dpi)
    if format.isSheet || indices.count == 1 {
      grouped = separate
      return
    }
    let breaks = zip(indices, indices.dropFirst()).map { first, second in
      second != first + 1 || stripIndices[first] != stripIndices[second]
        || !Self.neighbors(regions[first], regions[second], format: format)
    }
    grouped = Self.group(areas, breaks: breaks, dpi: dpi, mount: mount)
  }

  // Perforations and skew can make neighboring targets slightly overlap. Measure
  // advance between centers because a padded 35 mm frame may be a square.
  private static func neighbors(_ first: CGRect, _ second: CGRect, format: FilmFormat) -> Bool {
    let dx = second.midX - first.midX
    let dy = second.midY - first.midY
    let horizontal = abs(dx) > abs(dy)
    let advance = horizontal ? dx : dy
    let drift = abs(horizontal ? dy : dx)
    let gap = horizontal ? second.minX - first.maxX : second.minY - first.maxY
    let length = horizontal ? min(first.width, second.width) : min(first.height, second.height)
    let breadth = horizontal ? min(first.height, second.height) : min(first.width, second.width)
    let maxGap: CGFloat = format.isMedium ? 6 : 4
    return advance > 0 && drift <= min(breadth / 3, 1 + advance * 0.25)
      && gap >= -length / 2 && gap <= maxGap
  }

  // At most 64 proof tiles. Minimize passes, then prefer the partition with
  // the least extra bed area. The only possible cuts are real frame boundaries.
  private static func group(_ areas: [CGRect], breaks: [Bool], dpi: Int, mount: ScanMount) -> Plan {
    var best = Array(repeating: Plan([], dpi: dpi), count: areas.count + 1)
    for start in areas.indices.reversed() {
      var bounds = areas[start]
      best[start] = Plan([bounds] + best[start + 1].areas, dpi: dpi)
      for end in (start + 1)..<areas.count {
        if breaks[end - 1] { break }
        bounds = bounds.union(areas[end])
        guard ScanArea.fits(bounds, dpi: dpi, mount: mount) else { break }
        let option = Plan([bounds] + best[end + 1].areas, dpi: dpi)
        let current = best[start]
        if option.areas.count < current.areas.count
          || (option.areas.count == current.areas.count && option.megabytes < current.megabytes)
        {
          best[start] = option
        }
      }
    }
    return best[0]
  }
}
