import Foundation
import Testing

@testable import Emulsion

@Suite(.serialized)
struct WhiteFrameTests {
  @Test func rejectsInvalidAndOversizedRastersBeforeAllocation() {
    #expect(WhiteFrame.dimensions(width: Int.max, height: 2) == nil)
    #expect(WhiteFrame.dimensions(width: 0, height: 200) == nil)
    #expect(WhiteFrame.dimensions(width: RasterIO.pixelLimit, height: 1) == nil)
    #expect(throws: CocoaError.self) {
      try WhiteFrame.render(Raster(width: 3, height: 1, pixels: [0, 1, 2]))
    }
  }

  @Test(arguments: [(1, 1), (3, 21), (367, 245), (245, 367)])
  func retainsEvery16BitSampleAndBothDensities(width: Int, height: Int) throws {
    let raw = (0..<(width * height * 3)).map { UInt16(truncatingIfNeeded: $0 * 173) }
    let original = Raster(
      width: width, height: height, pixels: raw, dpi: ScanResolution(x: 2400, y: 1200))
    let result = try WhiteFrame.render(original)
    let size = try #require(WhiteFrame.dimensions(width: width, height: height))
    #expect(result.width == size.width && result.height == size.height)
    #expect(result.pixels.count == result.width * result.height * 3)
    #expect(result.dpi == original.dpi)
    try checkInterior(original, result)
  }

  private func checkInterior(_ original: Raster, _ result: Raster) throws {
    let dx = (result.width - original.width) / 2
    let dy = (result.height - original.height) / 2
    try #require(dx > 0 && dy > 0)
    let count = original.width * 3
    let identical = (0..<original.height).allSatisfy { y in
      let start = ((y + dy) * result.width + dx) * 3
      let source = y * count
      return result.pixels[start..<(start + count)].elementsEqual(
        original.pixels[source..<(source + count)])
    }
    #expect(identical)
  }

  @Test func scalesWithTheShortSideForLandscapeAndPortrait() throws {
    let full = try #require(WhiteFrame.dimensions(width: 3500, height: 2360))
    let half = try #require(WhiteFrame.dimensions(width: 1180, height: 1750))
    #expect(abs(full.width - 2 * half.height) <= 2)
    #expect(abs(full.height - 2 * half.width) <= 2)
    #expect((30...60).contains(full.width - 3500))
    #expect((30...60).contains(full.height - 2360))
  }

  @Test func visibleDarkFilmTransitionsFollowTheAsymmetricGate() throws {
    let image = Raster(
      width: 1750, height: 1180, pixels: Array(repeating: 4000, count: 1750 * 1180 * 3))
    let print = try WhiteFrame.render(image)
    try checkInterior(image, print)
    // The lab JPEGs have a narrower left recess and a wider upper right shoulder.
    // Sample medians at half scale so grain cannot move a whole rail.
    func width(_ fraction: Double, fromRight: Bool = false) -> Int {
      let center = Int(Double(print.height) * fraction)
      return ((center - 16)...(center + 16)).map { y in
        (0..<24).first { offset in
          let x = fromRight ? print.width - 1 - offset : offset
          return print.pixels[(y * print.width + x) * 3 + 1] < 32000
        } ?? 24
      }.sorted()[16]
    }
    #expect((6...8).contains(width(0.1)))
    #expect((2...3).contains(width(0.5)))
    #expect((10...12).contains(width(0.9)))
    #expect((13...16).contains(width(0.1, fromRight: true)))
    #expect((7...9).contains(width(0.5, fromRight: true)))
    #expect((9...11).contains(width(0.9, fromRight: true)))
  }

  @Test(arguments: [1, 2])
  func lowerRightDyeStaysAttachedToTheOpening(divisor: Int) throws {
    let width = 3500 / divisor
    let height = 2360 / divisor
    let input = Raster(
      width: width, height: height, pixels: Array(repeating: 4000, count: width * height * 3))
    let output = try WhiteFrame.render(input)
    // Walking inward from the paper, a visible stain must not turn back
    // into bare paper before reaching the film.
    var tintedColumns = 0
    for dx in (24 / divisor)...(66 / divisor) {
      var sawDye = false
      for dy in 0...(35 / divisor) {
        let index = ((output.height - 1 - dy) * output.width + output.width - 1 - dx) * 3
        let green = output.pixels[index + 1] / 257
        if sawDye { #expect(green <= 240) }
        if green < 211 { sawDye = true }
        if dx * divisor <= 36, dy == 13 / divisor, green < 230 { tintedColumns += 1 }
      }
      #expect(sawDye)
    }
    #expect(tintedColumns >= 6 / divisor)
  }

  @Test func rightEdgeWidthDriftsAcrossSectionsWithoutPixelChatter() throws {
    let input = Raster(
      width: 1750, height: 1180, pixels: Array(repeating: 4000, count: 1750 * 1180 * 3))
    let output = try WhiteFrame.render(input)
    // Measure away from the recess and corner. Section averages separate
    // broad movement of the edge from individual grains.
    let widths = (920..<1160).map { y in
      (0..<15).first { dx in
        let x = output.width - 1 - dx
        return output.pixels[(y * output.width + x) * 3 + 1] < 32_000
      } ?? 15
    }
    let sections = stride(from: 0, to: widths.count, by: 20).map { start in
      Double(widths[start..<(start + 20)].reduce(0, +)) / 20
    }.sorted()
    let span = try #require(sections.last) - #require(sections.first)
    #expect(span >= 1.0)
    let jumps = zip(widths, widths.dropFirst()).map { abs($0 - $1) }
    #expect(jumps.reduce(0, +) < widths.count / 3)
  }

  @Test func lowerRightRimBreakFollowsTheGateInPortrait() throws {
    let pixels = [UInt16](repeating: 4000, count: 1750 * 1180 * 3)
    let wide = try WhiteFrame.render(Raster(width: 1750, height: 1180, pixels: pixels))
    let tall = try WhiteFrame.render(Raster(width: 1180, height: 1750, pixels: pixels))
    // The rim narrows before the amber shoulder at the right corner.
    func green(_ offsets: ClosedRange<Int>) -> Int {
      let samples = offsets.flatMap { dx in
        (5...6).map { dy in
          let x = wide.width - 1 - dx
          let y = wide.height - 1 - dy
          return Int(wide.pixels[(y * wide.width + x) * 3 + 1]) / 257
        }
      }
      return samples.sorted()[samples.count / 2]
    }
    #expect(green(22...25) > 242)
    #expect(green(15...17) < 230)
    #expect(green(35...41) < 230)
    let rotatesWithPrint = (0..<wide.height).allSatisfy { y in
      (0..<wide.width).allSatisfy { x in
        let rotated = ((wide.width - 1 - x) * tall.width + y) * 3
        let source = (y * wide.width + x) * 3
        let original = wide.pixels[source..<(source + 3)]
        return original.elementsEqual(tall.pixels[rotated..<(rotated + 3)])
      }
    }
    #expect(rotatesWithPrint)
  }

  @Test func longEdgesSoftenAtDifferentRatesAndBrightGlassStaysNeutral() throws {
    let width = 1750
    let height = 1180
    var pixels = [UInt16](repeating: 16 * 257, count: width * height * 3)
    for row in 0..<height {
      let end = (row + 1) * width * 3
      let start = end - 500 * 3
      pixels[start..<end] = ArraySlice(repeating: 203 * 257, count: end - start)
    }
    let input = Raster(width: width, height: height, pixels: pixels)
    let output = try WhiteFrame.render(input)
    try checkInterior(input, output)
    let pad = (output.height - height) / 2
    // At half size the dark upper rail spans more intermediate tones than
    // the lower one. Use column medians so isolated specks do not set the width.
    func transitionRows(bottom: Bool) -> Int {
      let counts = (100..<1100).map { x in
        (0..<pad).filter { offset in
          let y = bottom ? output.height - 1 - offset : offset
          let green = Int(output.pixels[(y * output.width + x) * 3 + 1]) / 257
          return (55...150).contains(green)
        }.count
      }
      return counts.sorted()[counts.count / 2]
    }
    let upper = transitionRows(bottom: false)
    let lower = transitionRows(bottom: true)
    #expect((3...5).contains(upper))
    #expect((2...4).contains(lower))
    #expect(upper > lower)
    let chroma = (1350..<1700).map { x in
      let i = (6 * output.width + x) * 3
      let red = output.pixels[i]
      let green = output.pixels[i + 1]
      let blue = output.pixels[i + 2]
      return (max(red, green, blue) - min(red, green, blue)) / 257
    }
    #expect(chroma.sorted()[chroma.count / 2] <= 8)
  }

  @Test func filmTintVariesAlongTheRimAndFadesNearHighlights() throws {
    let width = 1750
    var pixels = [UInt16](repeating: 4000, count: width * 1180 * 3)
    for index in pixels.indices where (index / 3) % width >= width / 2 {
      pixels[index] = 64000
    }
    let image = Raster(width: width, height: 1180, pixels: pixels)
    let result = try WhiteFrame.render(image)
    try checkInterior(image, result)
    func tint(_ x: Int) -> Int {
      let i = (7 * result.width + x) * 3
      return (Int(result.pixels[i]) - Int(result.pixels[i + 2])) / 257
    }
    let shadow = (50..<450).map(tint).sorted()
    let highlight = (1100..<1500).map(tint).sorted()
    #expect(shadow[360] - shadow[40] > 20)
    #expect(shadow[200] > 35)
    #expect(abs(highlight[200]) < 12)
  }

  @Test func paleMarginHasAnUnevenWarmTransitionIntoDarkFilm() throws {
    let original = Raster(
      width: 1750, height: 1180, pixels: Array(repeating: 4000, count: 1750 * 1180 * 3))
    let result = try WhiteFrame.render(original)
    let again = try WhiteFrame.render(original)
    #expect(result.pixels.elementsEqual(again.pixels))
    #expect(result.dpi == nil)
    let pad = (result.height - original.height) / 2
    var amberCount = 0
    var widths: [Int] = []
    for x in 50..<(result.width - 50) {
      var width = 0
      for y in 0..<pad {
        let i = (y * result.width + x) * 3
        let red = Int(result.pixels[i])
        let green = Int(result.pixels[i + 1])
        let blue = Int(result.pixels[i + 2])
        if y == 0 { try #require(min(red, green, blue) > 63000) }
        if red > green && green > blue && red - blue > 4000 { amberCount += 1 }
        if green > 30000 { width += 1 }
      }
      widths.append(width)
    }
    #expect(amberCount > result.width)
    #expect(Set(widths).count >= 3)
    let mean = Double(widths.reduce(0, +)) / Double(widths.count)
    #expect((5...11).contains(mean))
    let drift = zip(widths, widths.dropFirst()).map { abs($0 - $1) }.reduce(0, +)
    #expect(drift < widths.count / 2)
  }

  @Test(
    .enabled(
      if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil
        || ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"] != nil))
  func rendersCroppedPositiveFromScan() throws {
    let env = ProcessInfo.processInfo.environment
    let url: URL
    if let roll = env["EMULSION_ROLL"] {
      url = URL(fileURLWithPath: roll).appending(path: "GT-X900-2400.tif")
    } else {
      url = URL(fileURLWithPath: try #require(env["EMULSION_FULL_SCAN"]))
    }
    var strip = StripDetector.detect(try RasterIO.read(url))
    strip.balance = try FilmBalance.measure(strip)
    let frame = try #require(strip.frames.last(where: { !$0.partial }))
    let edit = Adjust(
      turns: frame.rect.height > frame.rect.width ? 3 : 0, mirrored: true,
      sharpness: 0.5, autoColor: true)
    let picture = try ColorEngine.render(strip, frame: frame, adjust: edit, maxSide: 0)
    let result = try WhiteFrame.render(picture)
    try checkInterior(picture, result)
    if let path = env["EMULSION_QA_DIR"] {
      let folder = URL(fileURLWithPath: path)
      try RasterIO.write(result, to: folder.appending(path: "SP3000-frame.jpg"))
    }
  }
}
