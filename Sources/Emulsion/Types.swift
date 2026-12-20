import CoreGraphics
import Foundation

struct ScanResolution: Sendable, Equatable {
  let x: Double
  let y: Double

  init?(x: Double?, y: Double?) {
    // Both axes must fit the JPEG density fields.
    let range = 1...Double(UInt16.max)
    guard let x, let y, range.contains(x), range.contains(y) else { return nil }
    self.x = x
    self.y = y
  }

  var transposed: Self? { Self(x: y, y: x) }
}

struct Raster: Sendable {
  let width: Int
  let height: Int
  let pixels: [UInt16]  // RGB interleaved top-to-bottom, native endian
  let dpi: ScanResolution?

  init(width: Int, height: Int, pixels: [UInt16], dpi: ScanResolution? = nil) {
    self.width = width
    self.height = height
    self.pixels = pixels
    self.dpi = dpi
  }

  var hasValidDimensions: Bool {
    width > 0 && height > 0 && width <= pixels.count / 3 / height
  }
}
struct Frame: Sendable {
  var rect: CGRect  // pixel bounds in deskewed image, origin top left
  var partial: Bool = false
}
struct Strip: Sendable {
  let image: Raster
  let frames: [Frame]
  var corrected = false
  var clippedBase = false
  var clippedShadows = false
  var balance: FilmBalance?
  var deskewSlope = 0.0
  var rawFileDigest: Data?
  var singleHorizontal: Bool?
  var singleBorder: CGRect?
}
struct FilmBase: Sendable, Equatable, Codable {
  let red: UInt16
  let green: UInt16
  let blue: UInt16

  var isValid: Bool { min(red, green, blue) >= 8 }
}
struct Adjust: Sendable, Equatable, Codable {
  var exposure = 0.0  // stops
  var contrast = 1.0
  var saturation = 1.0
  var cyan = 0.0  // positive adds cyan, range -1...1
  var magenta = 0.0
  var yellow = 0.0
  var zone = 0  // 0 all 1 shadows 2 mids 3 highs
  var gamma = 1.0  // input exponent
  var turns = 0  // clockwise quarter turns
  var mirrored = false
  var negative = true  // true to convert to positive
  var dust = false
  var monochrome = false
  var blackPoint = 0.0
  var whitePoint = 65535.0
  var midtone = 1.0
  var sharpness = 0.0
  var radius = 1  // pixels at full resolution
  var filmBase: FilmBase?
  // A missing key keeps recipes from earlier releases on their original conversion.
  var autoColor: Bool?
  var grainAware: Bool?
  var fullBorder: Bool?
  var whiteFrame: Bool?
  var rollBalance: RollBalance?

  var usesStripBalance: Bool { negative && !monochrome && autoColor == true }

  var balanced: Adjust {
    Adjust(
      gamma: gamma, turns: turns, mirrored: mirrored, dust: dust,
      sharpness: sharpness, radius: radius, filmBase: filmBase, autoColor: true,
      grainAware: grainAware, fullBorder: fullBorder, whiteFrame: whiteFrame)
  }

  var isValid: Bool {
    (-3...3).contains(exposure) && (0.2...2).contains(contrast) && (0...2).contains(saturation)
      && (0...3).contains(zone) && [cyan, magenta, yellow].allSatisfy { (-1...1).contains($0) }
      && (0.05...5).contains(gamma) && (-3...3).contains(turns) && blackPoint >= 0
      && whitePoint <= 65535 && whitePoint - blackPoint >= 1 && (0.2...5).contains(midtone)
      && (0...3).contains(sharpness) && (1...8).contains(radius) && (filmBase?.isValid ?? true)
      && (rollBalance?.isValid ?? true)
  }
}
