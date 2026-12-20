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
    let pad = max(1, Int((30 * Double(min(width, height)) / shortSide).rounded()))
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
        let outermost = x == 0 || y == 0 || x == size.width - 1 || y == size.height - 1
        let color = outermost ? paper : margin(image, x: x, y: y, pad: pad, scale: scale)
        let i = (y * size.width + x) * 3
        for c in 0..<3 { output[i + c] = UInt16(clamping: Int(color[c] * 257 + 0.5)) }
      }
    }
    return Raster(width: size.width, height: size.height, pixels: output, dpi: image.dpi)
  }

  // The long edges trace the film opening. The two short sides have different
  // recesses. Coordinates are normalized to the 3543 × 2397 lab examples.
  private struct Edge {
    let depth: Double
    let shoulder: Double
    let tint: RGB
    let flecks: Double
    let diffusion: Double
  }

  private static func rail(_ u: Double, length: Int, scale: Double, side: Int) -> Edge {
    let t = (u + 0.5) / Double(length)
    let sample = u / scale
    let end = side == 1 || side == 3
    let wander = correlated(sample / 50, side) + correlated(sample / 15, side + 5) * 0.55
    let roughness = correlated(sample / 3.7, side + 10) * 0.45
    let contour: Double
    let shoulder: Double
    if side < 2 {
      let arch = t - 0.48
      let gate = end ? 12.7 + 3 * arch + 13 * arch * arch : 19.6 - 5 * t + 13 * arch * arch
      contour = gate + wander * 1.45 + roughness + correlated(sample / 175, side + 15) * 1.8
      shoulder = (end ? 8.3 : 9.3) + 1.4 * wander + correlated(sample / 140, side + 19) * 1.6
    } else {
      let left =
        14.3 - 7 * t + 10.5 * smooth((t - 0.637) / 0.012)
        + 5.2 * smooth((t - 0.72) / 0.14)
      let right = 30.8 - 13.8 * min(t, 0.76)
      let recess =
        smooth((t - (end ? 0.34 : 0.354)) / 0.013)
        * smooth(((end ? 0.661 : 0.649) - t) / 0.012)
      let lip = end ? right : left
      let center = end ? 17.0 - 4.3 * (t - 0.4) : 5.35
      contour = lip + (center - lip) * recess + 0.4 * wander + 0.35 * roughness
      shoulder = 2.5 + 2.7 * recess + wander * 0.7
    }
    // Vary the position and width of the rim independently over long
    // stretches of film. Ease the displacement out at corners and recesses.
    let room = smooth(min(t, 1 - t) * Double(length) / (110 * scale))
    let drift = correlated(sample / 166, side + 61) * 2.1 + correlated(sample / 64, side + 67)
    let depth = min(29.4, max(4.4, contour + drift * room * smooth((contour - 6) / 9)))
    let width = shoulder * (1 + 0.37 * room * correlated(sample / 104, side + 73))
    let tone = correlated(sample / 90, side + 25) * 0.65 + correlated(sample / 12, side + 30) * 0.4
    let tint = RGB(30, 68, 100) + RGB(23, 39, 52) * tone
    let flecks = smooth(1.32 * correlated(sample / 22, side + 38))
    // In the Frontier scans the top fades into dark film more gradually
    // than the bottom. The side rails and their recesses stay much sharper.
    let diffusion = side < 2 ? (end ? 8.25 : 15.0) + 1.65 * wander : 1.6
    return Edge(
      depth: depth, shoulder: min(depth - 1.5, width), tint: tint, flecks: flecks * room,
      diffusion: diffusion)
  }

  private static func margin(
    _ image: Raster, x: Int, y: Int, pad: Int, scale: Double
  ) -> RGB {
    let portrait = image.height > image.width
    let width = max(image.width, image.height) + 2 * pad
    let height = min(image.width, image.height) + 2 * pad
    let u = portrait ? width - 1 - y : x
    let v = portrait ? x : y
    let gate = opening(x: u, y: v, width: width, height: height, scale: scale)
    let scene = extensionColor(image, x: x - pad, y: y - pad)
    let color = transition(scene, gate: gate, at: (u, v), scale: scale, bottom: v >= height / 2)
    if Double(u) < 38 * scale, Double(v) < 45 * scale {
      // A sliver of exposed paper cuts across the upper left curve.
      let across = (Double(u) + 0.5) / scale - 21
      let along = (Double(v) + 0.5) / scale - 27
      let line = across + 0.85 * along + noise(u, v) * 0.6
      let length = smooth((9 - abs(across)) / 5)
      let strength = length * smooth((3.1 - abs(line)) * min(0.6, scale))
      return color + (RGB(255, 241, 206) - color) * (strength * 0.85 * (1 - scene.y / 255))
    }
    return color
  }

  // Extend only the outer few samples. A full reflection doubles letters and
  // architectural lines at the narrowest parts of the gate.
  private static func extensionColor(_ image: Raster, x: Int, y: Int) -> RGB {
    let ix = max(0, min(image.width - 1, x))
    let iy = max(0, min(image.height - 1, y))
    let distance = max(abs(ix - x), abs(iy - y))
    let inset = Int(sqrt(Double(distance - 1)))
    let cx = ix + (ix - x).signum() * inset
    let cy = iy + (iy - y).signum() * inset
    func sample(_ u: Int, _ v: Int) -> RGB {
      let column = min(image.width - 1, max(0, u))
      let row = min(image.height - 1, max(0, v))
      let i = (row * image.width + column) * 3
      return RGB(
        Double(image.pixels[i]), Double(image.pixels[i + 1]), Double(image.pixels[i + 2])) / 257
    }
    let center = sample(cx, cy)
    let neighbors =
      sample(cx - inset, cy + 1) + sample(cx + inset, cy - 1)
      + sample(cx - 1, cy - inset) + sample(cx + 1, cy + inset)
    return center + (neighbors * 0.25 - center) * smooth(Double(distance) / 10)
  }

  private static func opening(x: Int, y: Int, width: Int, height: Int, scale: Double) -> Edge {
    let dx = (Double(min(x, width - 1 - x)) + 0.5) / scale
    let dy = (Double(min(y, height - 1 - y)) + 0.5) / scale
    let right = x >= width / 2
    let bottom = y >= height / 2
    let horizontal = rail(Double(x), length: width, scale: scale, side: bottom ? 1 : 0)
    let vertical = rail(Double(y), length: height, scale: scale, side: right ? 3 : 2)
    let a = dx - vertical.depth
    let b = dy - horizontal.depth
    // The long rails curve into each short side independently. Taper the stain
    // at corners rather than tracing a second concentric rounded rectangle.
    let radiusX = right ? (bottom ? 42.0 : 35.0) : (bottom ? 11.0 : 22.0)
    let radiusY = bottom ? 13.0 : 18.0
    let arc = 1 - hypot(max(0, 1 - a / radiusX), max(0, 1 - b / radiusY))
    let distance = min(a, b, arc * min(radiusX, radiusY))
    let mix = smooth(0.5 + (a - b) / (right ? 36 : 22))
    let stain = vertical.shoulder + (horizontal.shoulder - vertical.shoulder) * mix
    // Pinch the rim, then widen it along the lower right arc. The dye
    // shares the opening's distance field so it stays attached to the film.
    let corner = right && bottom ? smooth((66 - dx) / 26) * smooth((32 - dy) / 14) : 0
    let taper = smooth((53 - dx) / 24) * smooth((dx - 17) / 11)
    let reach = min(6.9, max(0, dy - 13.25 - (dx - 29) * 0.1 - distance))
    let shoulder = stain + (2.7 + reach * taper - stain) * corner
    return Edge(
      depth: distance,
      shoulder: min(shoulder, min(dx, dy) - 1.2 - distance),
      tint: vertical.tint + (horizontal.tint - vertical.tint) * mix,
      flecks: horizontal.flecks * mix,
      diffusion: vertical.diffusion + (horizontal.diffusion - vertical.diffusion) * mix)
  }

  private static func transition(
    _ scene: RGB, gate: Edge, at position: (Int, Int), scale: Double, bottom: Bool
  ) -> RGB {
    let (x, y) = position
    let footprint = max(1, 1 / scale)
    let d = gate.depth
    let grain = noise(x, y) * (0.3 + 0.45 * smooth(gate.diffusion / 8))
    let shade = 1 - scene.y / 255
    let density = shade * smooth(shade / 0.62)
    let clear = paper + grain * 0.85
    let stainLimit = d + gate.shoulder
    let rim = smooth(0.5 + (stainLimit + grain * 0.48) / (1.65 + footprint))
    let spread = max(1.6, gate.diffusion * (0.22 + 0.78 * density))
    let inner = smooth(0.5 + (d + grain * 0.7) / (spread + footprint))
    let mottling =
      correlated(Double(x) / (4 * scale), 81) * 0.10
      + correlated(Double(y) / (4 * scale), 82) * 0.08 + noise(x, y + 7) * 0.05
    let stain = gate.tint * ((1 + mottling) * density)
    let ridge = max(0, 1 - abs(stainLimit - 0.7) / (1 + footprint))
    let color = clear - stain * (1 + 0.45 * ridge) + grain * (12 * density)
    let border = clear + (color - clear) * rim
    let base = border + (scene - border) * inner
    let detail = microstructure(x: x, y: y, gate: gate, scale: scale, bottom: bottom)
    return base + detail * (density * rim)
  }

  private static func microstructure(
    x: Int, y: Int, gate: Edge, scale: Double, bottom: Bool
  ) -> RGB {
    let u = Double(x) / scale
    let v = Double(y) / scale
    let distance = gate.depth
    // Interrupt the edge in short, uneven clusters that fade at the corners.
    let cluster = correlated(u / 1.6, 52) + 0.32 * correlated(u / 4.1, 57)
    let fleck = smooth((cluster - 0.12) * 1.55) * gate.flecks * min(1, scale)
    let fringe = max(0, 1 - abs(distance - 0.5) / 3.5)
    let cast = correlated(u / 9, 55) + 0.3 * correlated(v / 7, 56)
    let leak = RGB(22, -9, 8) * cast * fringe
    let texture = noise(x, y + 17) * min(1, scale) * fringe * (0.25 + 0.6 * gate.flecks)
    if bottom {
      // On the lower rail the light tips sit just inside the image boundary.
      let tip = max(0, 1 - abs(distance - 1.75) / 2)
      return leak + RGB(repeating: 24 * texture) + RGB(77, 106, 99) * (tip * fleck)
    }
    let spot = max(0, 1 - abs(distance + gate.diffusion * 0.30) / 1.95)
    return leak + RGB(repeating: 18 * texture - 125 * spot * fleck)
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
