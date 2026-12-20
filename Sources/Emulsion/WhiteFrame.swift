import Foundation

/// Reconstruct the narrow white scan gate after grading. The original image is
/// copied verbatim, including its corners. Only the added margin is synthesized.
enum WhiteFrame {
  private typealias RGB = SIMD3<Double>
  private static let paper = RGB(253, 253, 251)
  private static let shortSide = 2360.0

  static func dimensions(width: Int, height: Int) -> (width: Int, height: Int)? {
    guard width > 0, height > 0, width <= RasterIO.pixelLimit / height else { return nil }
    // Leave room for the rounded gate without covering the picture.
    let pad = max(1, Int((26 * Double(min(width, height)) / shortSide).rounded()))
    let result = (width: width + pad * 2, height: height + pad * 2)
    return result.width <= RasterIO.pixelLimit / result.height ? result : nil
  }

  static func render(_ image: Raster) throws -> Raster {
    guard image.hasValidDimensions,
      let size = dimensions(width: image.width, height: image.height)
    else { throw CocoaError(.fileReadCorruptFile) }
    try Task.checkCancellation()
    let pad = (size.width - image.width) / 2
    let scale = Double(min(image.width, image.height)) / shortSide
    var output = [UInt16](repeating: 0, count: size.width * size.height * 3)
    for y in 0..<size.height {
      if y.isMultiple(of: 32) { try Task.checkCancellation() }
      let hasPicture = (pad..<(pad + image.height)).contains(y)
      if hasPicture {
        let start = ((y * size.width) + pad) * 3
        let source = (y - pad) * image.width * 3
        let count = image.width * 3
        output[start..<(start + count)] = image.pixels[source..<(source + count)]
      }
      // Traverse only the padding, skipping the entire interior in one step.
      let columns = hasPicture ? 2 * pad : size.width
      for column in 0..<columns {
        let x = hasPicture && column >= pad ? column + image.width : column
        let color = pad == 1 ? paper : margin(image, x: x, y: y, pad: pad, scale: scale)
        let i = (y * size.width + x) * 3
        for c in 0..<3 { output[i + c] = UInt16(clamping: Int(color[c] * 257 + 0.5)) }
      }
    }
    return Raster(width: size.width, height: size.height, pixels: output, dpi: image.dpi)
  }

  private struct Edge {
    let distance: Double
    let bleed: Double
  }

  private static func margin(
    _ image: Raster, x: Int, y: Int, pad: Int, scale: Double
  ) -> RGB {
    let width = image.width + 2 * pad
    let height = image.height + 2 * pad
    let horizontal = edge(y, size: height, along: x, length: width, scale: scale)
    let vertical = edge(x, size: width, along: y, length: height, scale: scale)
    let dx = vertical.distance
    let dy = horizontal.distance
    let radius = 13.0
    let d = max(dx, dy) < radius ? radius - hypot(radius - dx, radius - dy) : min(dx, dy)
    let weight = smooth(0.5 + (dx - dy) / 12)
    let bleed = vertical.bleed + (horizontal.bleed - vertical.bleed) * weight
    // Reflect the last few samples into the extra space between crop and gate.
    let ix = reflected(x - pad, extent: image.width)
    let iy = reflected(y - pad, extent: image.height)
    let i = (iy * image.width + ix) * 3
    let scene =
      RGB(
        Double(image.pixels[i]), Double(image.pixels[i + 1]), Double(image.pixels[i + 2])) / 257
    return transition(scene, d: d, bleed: bleed, scale: scale, grain: noise(x, y))
  }

  private static func reflected(_ position: Int, extent: Int) -> Int {
    if position < 0 { return -1 - position }
    return position < extent ? position : 2 * extent - 1 - position
  }

  // Distances are in pixels of a 3543 × 2397 scan. Opposite rails share a
  // slight tilt. The carrier opens out in the middle of each short edge.
  private static func edge(
    _ position: Int, size: Int, along: Int, length: Int, scale: Double
  ) -> Edge {
    let offset = (Double(min(position, size - position - 1)) + 0.5) / scale
    guard offset < 38 else { return Edge(distance: offset, bleed: 0) }
    let near = position < size / 2
    let long = length >= size
    let t = (Double(along) + 0.5) / Double(length) - 0.5
    let seed = (long ? 1 : 3) + (near ? 0 : 1)
    let u = Double(along) / scale
    let drift = correlated(u / 220, seed) * 1.25 + correlated(u / 31, seed + 4) * 0.8
    let rough = correlated(u / 4, seed + 8) * 0.6 + noise(along, seed + 12) * 0.25
    let baseline: Double
    let bleed: Double
    if long {
      baseline = near ? 18.5 - 5 * t : 14 + 4 * t + 13 * t * t
      bleed = 9.5 + drift * 0.65
    } else {
      let recess = smooth((0.142 - abs(t)) / 0.016)
      baseline = (near ? 16.5 + 7 * t : 19.5 - 6 * t) - 6 * recess
      bleed = 3.5 + 3 * recess + drift * 0.6
    }
    let depth = min(21.5, max(9.5, baseline + drift + rough))
    return Edge(distance: offset - depth, bleed: bleed)
  }

  // Light through the gate washes out the dye on bright edges. The amber
  // shoulder and its fine grain are most visible beside dense shadows.
  private static func transition(
    _ scene: RGB, d: Double, bleed: Double, scale: Double, grain: Double
  ) -> RGB {
    let footprint = max(1, 1 / scale)
    let rim = smooth(0.5 + (d + bleed) / (1.6 + footprint))
    let picture = smooth(0.5 + (d + grain * 0.7) / (0.46 * bleed + footprint))
    let density = 1 - scene.y / 255
    let stain = RGB(37, 80, 110) * (density * rim)
    let margin = paper - stain + grain * (0.55 + 12 * rim * density)
    return margin + (scene - margin) * picture
  }

  private static func smooth(_ value: Double) -> Double {
    let t = min(1, max(0, value))
    return t * t * (3 - 2 * t)
  }

  private static func correlated(_ position: Double, _ seed: Int) -> Double {
    let i = Int(position)
    let a = noise(i, seed)
    return a + (noise(i + 1, seed) - a) * smooth(position - Double(i))
  }

  // A coordinate hash keeps the contour repeatable across renders and threads.
  private static func noise(_ x: Int, _ y: Int) -> Double {
    var n = UInt32(truncatingIfNeeded: x) &* 0x9e37_79b9 &+ UInt32(truncatingIfNeeded: y)
    n = (n ^ (n >> 16)) &* 0x7feb_352d
    n = (n ^ (n >> 15)) &* 0x846c_a68b
    return Double(n ^ (n >> 16)) * (2 / Double(UInt32.max)) - 1
  }
}
