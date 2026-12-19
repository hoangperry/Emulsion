import Foundation
import Testing

@testable import Emulsion

private func makeNegative(
  horizontal: Bool, slope: Double, length: Int = 505, offset: Int = 0, pitch: Double = 152
)
  -> Raster
{
  let width = horizontal ? length : 180
  let height = horizontal ? 180 : length
  var pixels = [UInt16](repeating: 65535, count: width * height * 3)
  for y in 0..<height {
    for x in 0..<width {
      let u = Double((horizontal ? y : x) - 90)
      let v = Double((horizontal ? x : y) - 252)
      let distance = abs(u - slope * v)
      let position = v + slope * u + 252 + Double(offset)
      guard distance < 70, position >= 8 else { continue }
      let phase = (position - 8).truncatingRemainder(dividingBy: pitch)
      if distance > 52, distance < 61, phase.truncatingRemainder(dividingBy: 19) < 8 { continue }
      let photo = distance < 48 && phase >= 4 && phase < pitch - 4
      let value: UInt16 = photo ? 14000 : 36000
      let index = (y * width + x) * 3
      pixels[index] = value
      pixels[index + 1] = value / 2
      pixels[index + 2] = value / 3
    }
  }
  return Raster(width: width, height: height, pixels: pixels)
}

@Test(arguments: [false, true])
func separatesSkewedFilm(horizontal: Bool) throws {
  let strip = StripDetector.detect(
    makeNegative(horizontal: horizontal, slope: horizontal ? 0.045 : -0.045))
  #expect(strip.frames.count == 4)
  #expect(!strip.clippedBase)
  #expect(strip.frames.map(\.partial) == [false, false, false, true])
  for frame in strip.frames.prefix(3) {
    let rect = frame.rect
    #expect(abs((horizontal ? rect.width : rect.height) - 144) < 7)
    #expect(abs((horizontal ? rect.height : rect.width) - 96) < 7)
    #expect(abs((horizontal ? rect.midY : rect.midX) - 90) < 3)
  }
  let first = try #require(strip.frames.first)
  #expect(abs((horizontal ? first.rect.minX : first.rect.minY) - 12) < 4)
}

@Test func preservesIndividualFrame() {
  let image = Raster(width: 150, height: 100, pixels: .init(repeating: 22000, count: 45000))
  let strip = StripDetector.detect(image)
  #expect(strip.frames.map(\.rect) == [CGRect(x: 0, y: 0, width: 150, height: 100)])
  #expect(strip.image.pixels == image.pixels)
}

@Test(arguments: [false, true], 0..<3)
func detectsFramesWhenOneChannelIsClipped(horizontal: Bool, channel: Int) {
  let image = makeNegative(horizontal: horizontal, slope: -0.055)
  var pixels = image.pixels
  for offset in stride(from: 0, to: pixels.count, by: 3) where pixels[offset] < .max {
    pixels[offset + channel] = 65535
  }
  let strip = StripDetector.detect(Raster(width: image.width, height: image.height, pixels: pixels))
  #expect(strip.frames.map(\.partial) == [false, false, false, true])
  for (index, frame) in strip.frames.prefix(3).enumerated() {
    let start = horizontal ? frame.rect.minX : frame.rect.minY
    #expect(abs(start - Double(12 + index * 152)) < 4)
  }
}

@Test func separatesThinNegativesWithTwoPercentContrast() {
  let image = makeNegative(horizontal: false, slope: 0)
  var pixels = image.pixels
  for i in stride(from: 0, to: pixels.count, by: 3) where pixels[i] == 14000 {
    pixels[i] = 35280
    pixels[i + 1] = 17640
    pixels[i + 2] = 11760
  }
  let strip = StripDetector.detect(Raster(width: image.width, height: image.height, pixels: pixels))
  #expect(strip.frames.map(\.partial) == [false, false, false, true])
  for frame in strip.frames.prefix(3) {
    #expect(frame.rect.height == 142)
  }
}

@Test func ignoresLongitudinalScratchAndDustAcrossNarrowGaps() {
  let image = makeNegative(horizontal: false, slope: 0)
  var pixels = image.pixels
  for y in 0..<image.height {
    for x in [3, 4, 177, 178] {
      for channel in 0..<3 { pixels[(y * image.width + x) * 3 + channel] = 0 }
    }
    // Dark debris covers a small part of every otherwise clear separator.
    for x in 65..<71 where (y + 144) % 152 < 4 || (y + 144) % 152 >= 148 {
      let i = (y * image.width + x) * 3
      pixels[i] = 0
      pixels[i + 1] = 0
      pixels[i + 2] = 0
    }
  }
  let strip = StripDetector.detect(Raster(width: image.width, height: image.height, pixels: pixels))
  #expect(strip.frames.map(\.partial) == [false, false, false, true])
  for frame in strip.frames {
    #expect(abs(frame.rect.width - 96) < 7)
    #expect(abs(frame.rect.midX - 90) < 3)
  }
}

@Test(arguments: [false, true])
func balancesAllRowsAndLeavesOutsideFilmUntouched(horizontal: Bool) throws {
  let width = horizontal ? 1500 : 400
  let height = horizontal ? 400 : 1500
  let span = 40..<360
  let frames = [0..<480, 510..<990, 1020..<1500]
  var pixels = [UInt16](repeating: 0, count: width * height * 3)
  for y in 0..<height {
    for x in 0..<width {
      let u = horizontal ? y : x
      let i = (y * width + x) * 3
      for c in 0..<3 { pixels[i + c] = UInt16(20000 + u * (10 + c)) }
    }
  }
  let input = Raster(width: width, height: height, pixels: pixels)
  let output = try #require(
    FlatField.compensate(
      input, rows: frames, span: span,
      horizontal: horizontal, slope: 0))
  for v in [0, 400, 749, 750, 1160, 1499] {
    for u in [0, 39, 61, 200, 319, 360, 399] {
      let i = 3 * (horizontal ? u * width + v : v * width + u)
      for c in 0..<3 {
        let expected = span.contains(u) ? 200 : u
        #expect(output.pixels[i + c] == UInt16(20000 + expected * (10 + c)))
      }
    }
  }
}

@Test(arguments: [0.12, -0.12, 0.16, -0.16])
func separatesFilmWhenSkewClipsOuterEdges(slope: Double) {
  let strip = StripDetector.detect(makeNegative(horizontal: false, slope: slope))
  #expect(strip.frames.map(\.partial) == [false, false, false, true])
  for (index, frame) in strip.frames.prefix(3).enumerated() {
    #expect(abs(frame.rect.midY - Double(84 + index * 152)) < 4)
    #expect(abs(frame.rect.width - 96) < 7)
  }
}

@Test func separatesFramesWhenEarlyGapsHaveRedFalloff() {
  let source = makeNegative(horizontal: false, slope: 0)
  var pixels = source.pixels
  for index in stride(from: 0, to: 201 * source.width * 3, by: 3) where pixels[index] < .max {
    pixels[index] = UInt16(Double(pixels[index]) * 0.915)
  }
  let strip = StripDetector.detect(
    Raster(width: source.width, height: source.height, pixels: pixels))
  #expect(strip.frames.map(\.partial) == [false, false, false, true])
}

@Test func correctsStrongColumnGradientEvenWhenFilmIsTilted() throws {
  let span = 30..<370
  let rows = [0..<460, 490..<950, 980..<1440]
  var pixels: [UInt16] = []
  for y in 0..<1440 {
    for x in 0..<400 {
      let sample = UInt16(11000 + (x + 60 - y / 12) * 105)
      pixels.append(contentsOf: [sample, sample, sample])
    }
  }
  let image = Raster(width: 400, height: 1440, pixels: pixels)
  let balanced = try #require(
    FlatField.compensate(
      image, rows: rows, span: span, horizontal: false, slope: -1.0 / 12))
  for y in [475, 720, 965] {
    let corrected = stride(from: 48, to: 352, by: 5).map { x in
      Int(balanced.pixels[(y * 400 + x) * 3])
    }
    let brightest = try #require(corrected.max())
    let darkest = try #require(corrected.min())
    #expect(brightest - darkest < 550)
  }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ANR_FIXTURE"] != nil))
func separatesRemountedStrip() throws {
  guard let path = ProcessInfo.processInfo.environment["EMULSION_ANR_FIXTURE"] else { return }
  let strip = StripDetector.detect(try RasterIO.read(URL(fileURLWithPath: path)))
  try #require(strip.frames.map(\.partial) == [false, false, false, false, false, true])
  for (frame, start) in zip(strip.frames, [261, 2072, 3840, 5611, 7433, 9225]) {
    #expect(abs(frame.rect.minY - Double(start)) < 10)
  }
  #expect(strip.clippedBase)
  let rect = strip.frames[3].rect
  let y = Int((rect.maxY + strip.frames[4].rect.minY) / 2)
  let reds = stride(from: Int(rect.midX) - 400, through: Int(rect.midX) + 400, by: 20).map { x in
    Int(strip.image.pixels[(y * strip.image.width + x) * 3])
  }.sorted()
  let spread = reds[reds.count - 3] - reds[2]
  #expect(spread < 2400)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_EDGE_FIXTURE"] != nil))
func flagsNearlyCompleteExposureThatRunsOffTheBed() throws {
  let path = try #require(ProcessInfo.processInfo.environment["EMULSION_EDGE_FIXTURE"])
  let strip = StripDetector.detect(try RasterIO.read(URL(fileURLWithPath: path)))
  try #require(strip.frames.count == 6)
  #expect(strip.frames.map(\.partial) == [false, false, false, false, false, true])
  let last = try #require(strip.frames.last)
  #expect(last.rect.height > 1650)
  #expect(last.rect.height < strip.frames[4].rect.height)
}

@Test(arguments: [false, true])
func comparesEdgeFramesToTheInteriorExposures(horizontal: Bool) {
  let clipped = StripDetector.detect(makeNegative(horizontal: horizontal, slope: 0, length: 452))
  let complete = StripDetector.detect(makeNegative(horizontal: horizontal, slope: 0, length: 462))
  #expect(clipped.frames.map(\.partial) == [false, false, true])
  #expect(complete.frames.map(\.partial) == [false, false, false])
}

@Test(arguments: [false, true])
func detectsShorterFrameWhenBothEndsTouchTheBed(horizontal: Bool) {
  let strip = StripDetector.detect(
    makeNegative(horizontal: horizontal, slope: 0, length: 287, offset: 12))
  #expect(strip.frames.map(\.partial) == [false, true])
  let full = StripDetector.detect(
    makeNegative(horizontal: horizontal, slope: 0, length: 296, offset: 12))
  #expect(full.frames.map(\.partial) == [false, false])
}

@Test(arguments: [false, true])
func warnsAboutClippedDenseFilmAwayFromTheGaps(horizontal: Bool) {
  let input = makeNegative(horizontal: horizontal, slope: 0)
  let original = StripDetector.detect(input).clippedShadows
  #expect(!original)
  var pixels = input.pixels
  for v in 38...105 {
    for u in 70...94 {
      let index = horizontal ? u * input.width + v : v * input.width + u
      pixels[index * 3 + 2] = 0
    }
  }
  let clipped = Raster(width: input.width, height: input.height, pixels: pixels)
  let low = StripDetector.detect(clipped).clippedShadows
  #expect(low)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_LOW_FIXTURE"] != nil))
func identifiesLostBlueEvenWhenFilmBaseIsUsable() throws {
  let file = try #require(ProcessInfo.processInfo.environment["EMULSION_LOW_FIXTURE"])
  let strip = StripDetector.detect(try RasterIO.read(URL(fileURLWithPath: file)))
  let (count, high, low) = (strip.frames.count, strip.clippedBase, strip.clippedShadows)
  #expect(count == 6)
  #expect(!high)
  #expect(low)
}

@Test func warnsAboutBothLimitsWithoutSuggestingAConflictingAdjustment() {
  let image = makeNegative(horizontal: false, slope: 0)
  func warning(high: Bool, low: Bool) -> String? {
    Strip(image: image, frames: [], clippedBase: high, clippedShadows: low).scanWarning
  }
  #expect(warning(high: false, low: false) == nil)
  let decrease = tr("giảm độ sáng", "lower the TIFF brightness")
  let increase = tr("tăng độ sáng", "raise the TIFF brightness")
  #expect(warning(high: true, low: false)?.contains(decrease) == true)
  #expect(warning(high: false, low: true)?.contains(increase) == true)
  let both = warning(high: true, low: true)
  #expect(both?.contains(tr("cả hai đầu", "both ends")) == true)
  #expect(both?.contains(decrease) == false && both?.contains(increase) == false)
}

@Test(arguments: [false, true])
func distinguishesHalfFramesFromAnIncompleteTail(horizontal: Bool) {
  let image = makeNegative(horizontal: horizontal, slope: 0.018, length: 503, pitch: 76)
  let strip = StripDetector.detect(image)
  #expect(strip.frames.map(\.partial) == [false, false, false, false, false, false, true])
}
