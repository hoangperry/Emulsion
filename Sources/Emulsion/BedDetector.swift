import Foundation

enum BedDetector {
  /// Scanner coordinates in millimetres, measured from the top-left of a TPU preview.
  static func regions(in image: Raster, dpi: Int) -> [CGRect] {
    guard dpi == 75 || dpi == 150, image.hasValidDimensions,
      image.pixels.count == image.width * image.height * 3
    else { return [] }

    let unit = 25.4 / Double(dpi)
    let width = min(image.width, 8 * dpi)
    let height = min(image.height, 10 * dpi)
    let bed = CGRect(
      x: 0, y: 0, width: min(203.2, Double(width) * unit),
      height: min(254, Double(height) * unit))
    let stride = width + 2
    var mask = orangeMask(image, width: width, height: height)
    var regions: [CGRect] = []
    var component: [Int] = []
    for seed in mask.indices where mask[seed] {
      if Task.isCancelled { return [] }
      collect(seed, mask: &mask, stride: stride, into: &component)
      guard let rect = filmBounds(component, stride: stride, unit: unit) else { continue }
      regions.append(rect.insetBy(dx: -4, dy: -4).intersection(bed))
    }
    return regions
  }

  // Preview only. Ignore the white lid and perforations, which normally saturate.
  static func hasRedClipping(_ image: Raster) -> Bool {
    guard image.hasValidDimensions else { return false }
    var film = 0
    var clipped = 0
    for index in stride(from: 0, to: image.width * image.height * 3, by: 3) {
      if image.pixels[index + 1] >= 56000 || image.pixels[index + 2] >= 56000 { continue }
      film += 1
      if image.pixels[index] >= 65400 { clipped += 1 }
    }
    return film > 128 && clipped * 25 > film
  }

  // The orange base separates negatives from white backlight and neutral holders.
  // An empty one-pixel border keeps neighbour lookups inside the array.
  private static func orangeMask(_ image: Raster, width: Int, height: Int) -> [Bool] {
    var mask = [Bool](repeating: false, count: (width + 2) * (height + 2))
    for y in 0..<height {
      if Task.isCancelled { break }
      for x in 0..<width {
        let i = (y * image.width + x) * 3
        let r = Int(image.pixels[i])
        let g = Int(image.pixels[i + 1])
        let b = Int(image.pixels[i + 2])
        if g < 56000, r - b > 1500, r * 10 > g * 11, r * 100 > b * 116 {
          mask[(y + 1) * (width + 2) + x + 1] = true
        }
      }
    }
    return mask
  }

  private static func collect(
    _ seed: Int, mask: inout [Bool], stride: Int, into points: inout [Int]
  ) {
    points.removeAll(keepingCapacity: true)
    points.append(seed)
    mask[seed] = false
    let offsets = [-1, 1, -stride, stride]
    var index = 0
    while index < points.count {
      let point = points[index]
      for delta in offsets where mask[point + delta] {
        mask[point + delta] = false
        points.append(point + delta)
      }
      index += 1
    }
  }

  private static func filmBounds(_ points: [Int], stride: Int, unit: Double) -> CGRect? {
    guard Double(points.count) * unit * unit >= 160 else { return nil }
    var left = stride
    var top = Int.max
    var right = 0
    var bottom = 0
    for p in points {
      let x = p % stride - 1
      let y = p / stride - 1
      left = min(left, x)
      right = max(right, x + 1)
      top = min(top, y)
      bottom = max(bottom, y + 1)
    }
    let width = right - left
    let height = bottom - top
    let length = max(width, height)
    guard Double(length) * unit >= 34, Double(points.count) * unit >= 5 * Double(length) else {
      return nil
    }

    // A tilted 35 mm strip can have a much wider bounding box. Check its median
    // transverse span, keeping the entire bounding box for the actual scan.
    var low = [Int](repeating: length, count: length)
    var high = [Int](repeating: 0, count: length)
    for p in points {
      let x = p % stride - 1 - left
      let y = p / stride - 1 - top
      let (u, v) = width > height ? (y, x) : (x, y)
      low[v] = min(low[v], u)
      high[v] = max(high[v], u + 1)
    }
    let spans = zip(high, low).map(-).sorted()
    guard (28...40).contains(Double(spans[length / 2]) * unit) else { return nil }
    let bounds = CGRect(
      x: Double(left) * unit, y: Double(top) * unit,
      width: Double(width) * unit, height: Double(height) * unit)
    // The far edge may turn neutral under uneven illumination. Use the
    // opposite edge of a 35 mm strip to recover its extent before padding.
    let breadth = Double(min(width, height)) * unit
    let trim = length / 50
    let leading = min(8, max(0, 34.5 - Double(high.sorted()[trim]) * unit))
    let trailing = min(8, max(0, Double(low.sorted()[length - 1 - trim]) * unit + 34.5 - breadth))
    if width > height {
      return CGRect(
        x: bounds.minX, y: bounds.minY - leading, width: bounds.width,
        height: breadth + leading + trailing)
    }
    return CGRect(
      x: bounds.minX - leading, y: bounds.minY, width: breadth + leading + trailing,
      height: bounds.height)
  }
}
