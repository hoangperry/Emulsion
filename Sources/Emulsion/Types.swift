import CoreGraphics
import Foundation

struct Raster: Sendable {
  let width: Int
  let height: Int
  let pixels: [UInt16]  // RGB interleaved top-to-bottom, native endian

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

  var isValid: Bool {
    (-3...3).contains(exposure) && (0.2...2).contains(contrast) && (0...2).contains(saturation)
      && (0...3).contains(zone) && [cyan, magenta, yellow].allSatisfy { (-1...1).contains($0) }
      && (0.05...5).contains(gamma) && (-3...3).contains(turns) && blackPoint >= 0
      && whitePoint <= 65535 && whitePoint - blackPoint >= 1 && (0.2...5).contains(midtone)
      && (0...3).contains(sharpness) && (1...8).contains(radius) && (filmBase?.isValid ?? true)
  }
}
