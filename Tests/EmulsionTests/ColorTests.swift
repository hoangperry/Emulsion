import Foundation
import Testing

@testable import Emulsion

struct ColorTests {
  let frame = Frame(rect: CGRect(x: 0, y: 0, width: 16, height: 16))
  func render(_ adjust: Adjust = Adjust(), side: Int = 0) throws -> Raster {
    let pixels = (0..<256).flatMap { i -> [UInt16] in
      let value = UInt16(15000 - i * 50)
      return [4 * value, 2 * value, value]
    }
    let scan = Raster(width: 16, height: 16, pixels: pixels)
    return try ColorEngine.render(
      Strip(image: scan, frames: [frame]), frame: frame,
      adjust: adjust, maxSide: side)
  }

  @Test func orangeBaseBecomesNeutral() throws {
    let rgb = try render().pixels
    #expect(rgb[0] < 5000)
    #expect(rgb[765] > 60000)
    for i in stride(from: 0, to: rgb.count, by: 3) {
      #expect(abs(Int(rgb[i]) - Int(rgb[i + 2])) < 50)
      if i > 0 { #expect(rgb[i] >= rgb[i - 3]) }
    }
  }

  @Test func bypassAndRotation() throws {
    let raw = try render(Adjust(negative: false))
    #expect(Array(raw.pixels.prefix(3)) == [60000, 30000, 15000])
    let rotated = try render(Adjust(turns: 1, negative: false))
    #expect(rotated.pixels[45] == raw.pixels[0])
    #expect(try render(side: 8).pixels.count == 192)
  }

  @Test func correctionIsSelective() throws {
    let baseline = try render().pixels
    let corrected = try render(Adjust(cyan: 0.8, zone: 1)).pixels
    #expect(corrected[192] < baseline[192])
    #expect(corrected[765] == baseline[765])
    #expect(try render(Adjust(exposure: 1)).pixels[300] > baseline[300])
  }

  @Test func invalidCropThrows() {
    let image = Raster(width: 1, height: 1, pixels: [1, 2, 3])
    #expect(throws: (any Error).self) {
      try ColorEngine.render(
        Strip(image: image, frames: []), frame: Frame(rect: .zero),
        adjust: Adjust(), maxSide: 0)
    }
  }

  @Test func isolatedDustDoesNotReplaceEdges() throws {
    let pixels: [UInt16] = (0..<25).flatMap { i -> [UInt16] in
      let tone: UInt16 = [0, 12, 18, 19].contains(i) ? 60000 : 10000
      return [tone, tone, tone]
    }
    let scan = Raster(width: 5, height: 5, pixels: pixels)
    let result = try ColorEngine.render(
      Strip(image: scan, frames: []), frame: frame,
      adjust: Adjust(negative: false, dust: true), maxSide: 0)
    #expect(result.pixels[0] == 60000)
    #expect(result.pixels[18 * 3] == 60000)
    #expect(result.pixels[12 * 3] == 60000)
    let isolated = Raster(width: 5, height: 5, pixels: pixels.map { $0 == 60000 ? 10000 : $0 })
    var spot = isolated.pixels
    spot.replaceSubrange(36...38, with: [60000, 60000, 60000])
    let dirty = Raster(width: 5, height: 5, pixels: spot)
    let cleaned = try ColorEngine.render(
      Strip(image: dirty, frames: []), frame: frame,
      adjust: Adjust(negative: false, dust: true), maxSide: 0)
    #expect(cleaned.pixels == isolated.pixels)
  }

  @Test func gammaAndReverseRotation() throws {
    let raw = try render(Adjust(negative: false))
    let reversed = try render(Adjust(turns: -1, negative: false))
    #expect(reversed.pixels[0] == raw.pixels[45])
    let half = try render(Adjust(turns: 2, negative: false))
    #expect(half.pixels[0] == raw.pixels[765])
    let squared = try render(Adjust(gamma: 2, negative: false))
    #expect(abs(Int(squared.pixels[0]) - 54932) < 2)
  }

  @Test func existingOutputIsPreserved() throws {
    let custom = Adjust(
      exposure: 0.8, contrast: 1.25, saturation: 0.7, cyan: 0.6,
      magenta: -0.9, yellow: 0.14, zone: 2, turns: -1, mirrored: true)
    let cases = [
      (Adjust(), 11_403_076_875), (Adjust(negative: false), 4_468_224_000), (custom, 8_362_179_624),
    ]
    for (adjust, reference) in cases {
      let pixels = try render(adjust).pixels
      #expect(pixels.enumerated().reduce(0) { $0 + Int($1.element) * ($1.offset + 1) } == reference)
    }
  }

  private func line(_ samples: [UInt16], adjust: Adjust) throws -> [UInt16] {
    let scan = Raster(width: samples.count, height: 1, pixels: samples.flatMap { [$0, $0, $0] })
    let area = Frame(rect: CGRect(x: 0, y: 0, width: samples.count, height: 1))
    let result = try ColorEngine.render(
      Strip(image: scan, frames: []), frame: area,
      adjust: adjust, maxSide: 0)
    return samples.indices.map { result.pixels[3 * $0] }
  }

  @Test func levelsKeepSixteenBitPrecisionAndClamp() throws {
    let adjust = Adjust(negative: false, blackPoint: 1000, whitePoint: 61000)
    let ramp: [UInt16] = [0, 1000, 16000, 31000, 31001, 61000, 65535]
    let mapped = try line(ramp, adjust: adjust)
    #expect(mapped == [0, 0, 16384, 32768, 32769, 65535, 65535])
    var lifted = adjust
    lifted.midtone = 2
    #expect(try line([1000, 16000, 61000], adjust: lifted) == [0, 32768, 65535])
    #expect(try render(Adjust(midtone: 2)).pixels[300] > render().pixels[300])
  }

  @Test func sharpeningPreservesFlatAreasAndExpandsWithRadius() throws {
    let low: UInt16 = 20000
    let high: UInt16 = 40000
    let edge = [low, low, low, low, high, high, high, high]
    let first = try line(edge, adjust: Adjust(negative: false, sharpness: 1))
    #expect(first[0] == low && first[2] == low && first[3] < low)
    #expect(first[4] > high && first[5] == high && first[7] == high)
    let wide = try line(edge, adjust: Adjust(negative: false, sharpness: 1, radius: 2))
    #expect(wide[2] < low && wide[5] > high)
    let strong = Adjust(negative: false, sharpness: 3, radius: 8)
    #expect(try line([43210], adjust: strong) == [43210])
    #expect(try line([0, 65535], adjust: strong) == [0, 65535])
  }

  @Test func sharpenMatchesDirectTwoDimensionalAverageAtEdgesAndAfterRotation() throws {
    let pixels = (0..<(7 * 12)).flatMap { i -> [UInt16] in
      let value = UInt16(24000 + (i * 719) % 9000)
      return [value, value + 100, value + 500]
    }
    let strip = Strip(image: Raster(width: 7, height: 12, pixels: pixels), frames: [])
    let source = try ColorEngine.render(
      strip, frame: frame, adjust: Adjust(turns: 1, negative: false), maxSide: 0)
    for radius in [1, 2, 8] {
      let settings = Adjust(turns: 1, negative: false, sharpness: 1, radius: radius)
      let sharp = try ColorEngine.render(strip, frame: frame, adjust: settings, maxSide: 0)
      for y in 0..<source.height {
        for x in 0..<source.width {
          var sum = 0
          var count = 0
          for row in max(0, y - radius)...min(y + radius, source.height - 1) {
            for column in max(0, x - radius)...min(x + radius, source.width - 1) {
              sum += Int(source.pixels[(row * source.width + column) * 3])
              count += 1
            }
          }
          let index = (y * source.width + x) * 3
          let difference = Double(source.pixels[index]) - Double(sum) / Double(count)
          for c in 0..<3 {
            #expect(
              Int(sharp.pixels[index + c]) - Int(source.pixels[index + c])
                == Int(difference.rounded()))
          }
        }
      }
    }
  }

  @Test func monochromeRemainsNeutralEvenWithPreviousColorGrades() throws {
    for negative in [false, true] {
      let gray = try render(Adjust(cyan: 0.6, zone: 2, negative: negative, monochrome: true)).pixels
      for i in stride(from: 0, to: gray.count, by: 3) {
        #expect(gray[i] == gray[i + 1] && gray[i + 1] == gray[i + 2])
      }
      #expect((gray[0] < gray[765]) == negative)
    }
  }

  @Test func filmBaseUsesLocalMedianInSourceCoordinates() throws {
    let base = FilmBase(red: 63000, green: 32000, blue: 16000)
    let samples = (0..<100).flatMap { i -> [UInt16] in
      if i == 0 { return [1, 1, 1] }
      return i % 10 < 4 ? [base.red, base.green, base.blue] : [12000, 9000, 6000]
    }
    let scan = Raster(width: 10, height: 10, pixels: samples)
    #expect(try ColorEngine.sampleFilmBase(scan, at: .zero) == base)
    #expect(throws: (any Error).self) {
      try ColorEngine.sampleFilmBase(scan, at: CGPoint(x: 10, y: 1))
    }
    #expect(throws: (any Error).self) {
      try ColorEngine.sampleFilmBase(scan, at: CGPoint(x: CGFloat.nan, y: 1))
    }
    #expect(try render(Adjust(filmBase: base)).pixels != render().pixels)
    #expect(
      try render(Adjust(negative: false, filmBase: base)).pixels
        == render(Adjust(negative: false)).pixels)
  }

  @Test func gradeSettingsRoundTripAndInvalidValuesAreRejected() throws {
    let settings = Adjust(
      monochrome: true, blackPoint: 300, whitePoint: 60000, midtone: 1.2,
      sharpness: 1.1, radius: 5, filmBase: FilmBase(red: 1200, green: 1100, blue: 1000))
    #expect(settings.isValid)
    let data = try JSONEncoder().encode(settings)
    #expect(try JSONDecoder().decode(Adjust.self, from: data) == settings)
    let invalid = [
      Adjust(contrast: .nan), Adjust(gamma: 0), Adjust(zone: 4), Adjust(turns: .max),
      Adjust(blackPoint: -1), Adjust(blackPoint: 100, whitePoint: 100),
      Adjust(whitePoint: 65536), Adjust(midtone: 0), Adjust(sharpness: .infinity),
      Adjust(radius: -1), Adjust(radius: 9), Adjust(filmBase: FilmBase(red: 1, green: 2, blue: 0)),
    ]
    for value in invalid {
      #expect(!value.isValid)
      #expect(throws: (any Error).self) { try render(value) }
    }
  }
}
