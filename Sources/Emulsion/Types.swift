import Foundation
import CoreGraphics

struct Raster: Sendable {
    let width: Int
    let height: Int
    let pixels: [UInt16] // RGB interleaved top-to-bottom, native endian
}
struct Frame: Sendable {
    var rect: CGRect // pixel bounds in deskewed image, origin top left
    var partial: Bool = false
}
struct Strip: Sendable {
    let image: Raster
    let frames: [Frame]
    var corrected = false
}
struct Adjust: Sendable, Equatable, Codable {
    var exposure = 0.0 // stops
    var contrast = 1.0
    var saturation = 1.0
    var cyan = 0.0 // positive adds cyan, range -1...1
    var magenta = 0.0
    var yellow = 0.0
    var zone = 0 // 0 all 1 shadows 2 mids 3 highs
    var gamma = 1.0 // input exponent
    var turns = 0 // clockwise quarter turns
    var mirrored = false
    var negative = true // true to convert to positive
    var dust = false
}
