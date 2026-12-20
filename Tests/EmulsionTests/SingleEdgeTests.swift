import Foundation
import Testing

@testable import Emulsion

@Suite(.serialized)
struct SingleEdgeTests {
  @Test func usesDetectedTransportAxisAndOuterBorderForASingleFrame() throws {
    let width = 400
    let height = 600
    let frame = Frame(rect: CGRect(x: 50, y: 200, width: 300, height: 200))
    var strip = Strip(
      image: Raster(
        width: width, height: height,
        pixels: Array(repeating: 16000, count: width * height * 3)),
      frames: [frame])
    strip.singleHorizontal = true
    strip.singleBorder = CGRect(x: 50, y: 150, width: 300, height: 300)

    let topBand = EdgeBand(strip, side: 1)
    let bottomBand = EdgeBand(strip, side: -1)
    let top = try #require(topBand)
    let bottom = try #require(bottomBand)
    #expect(top.horizontal)
    #expect(bottom.horizontal)
    #expect(top.width == width)
    #expect(bottom.width == width)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"] != nil))
  func readsAConfidentSingleFrameFullBorderScan() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"])
    let strip = StripDetector.detect(try RasterIO.read(URL(fileURLWithPath: path)))
    try #require(strip.frames.count == 1)
    try #require(strip.singleHorizontal != nil)
    try #require(strip.singleBorder != nil)

    let result = try EdgeReader.read(strip)
    let reading = try #require(result)
    let label = reading.suggestion(for: strip.frames, current: FilmLabel(first: 4))

    #expect(
      label.stock == "KODAK PRO 100",
      "Vision failed: \(reading.visionFailed), matches: \(reading.stockMatches), confidence: \(reading.stockConfidence)"
    )
    #expect(label.first == 4)
    #expect(label.format == .full)
    #expect(label.dxCode == "96-15")
    #expect(reading.automaticLabel(for: strip.frames) == nil)
  }
}
