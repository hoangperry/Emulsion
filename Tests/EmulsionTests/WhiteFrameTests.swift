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
