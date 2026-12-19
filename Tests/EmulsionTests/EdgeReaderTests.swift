import Foundation
import Testing

@testable import Emulsion

struct EdgeReaderTests {
  @Test func dxVerifiesSentinelsSeparatorsAndParity() throws {
    let bits = "101010" + "1110000" + "0" + "0001" + "001010" + "10" + "1" + "0101"
    let valid = bits.map { $0 == "1" }
    let code = try #require(EdgeCode(bits: valid))
    #expect(code.dxCode == "112-1")
    #expect(code.tick == 21)
    for index in valid.indices {
      var damaged = valid
      damaged[index].toggle()
      #expect(EdgeCode(bits: damaged) == nil)
    }
    let short = "101010" + "1110000" + "0" + "0001" + "0" + "0101"
    let old = try #require(EdgeCode(bits: short.map { $0 == "1" }))
    #expect(old.dxCode == code.dxCode)
    #expect(old.tick == nil)
    #expect(EdgeCode(bits: []) == nil)
  }

  @Test func numbersPreserveZerosAndHalfFrameSuffixes() {
    #expect(EdgeReader.tick("0") == 0)
    #expect(EdgeReader.tick("0A") == 1)
    #expect(EdgeReader.tick("1a") == 3)
    #expect(EdgeReader.tick("24A") == 49)
    #expect(EdgeReader.tick("400") == nil)
    #expect(EdgeReader.tick("5B") == nil)
    #expect(EdgeReader.tick("00") == nil)
  }

  @Test func frameGeometryIsMeasuredAlongTheStrip() {
    #expect(EdgeFormat.infer(ratio: 0.75) == .half)
    #expect(EdgeFormat.infer(ratio: 1.53) == .full)
    #expect(EdgeFormat.infer(ratio: 2.7) == .panoramic)
    #expect(EdgeFormat.infer(ratio: 1.05) == nil)
  }

  @Test func blankOrCroppedScansHaveNoEdgeMetadata() throws {
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 600, height: 400))
    let image = Raster(width: 1200, height: 640, pixels: Array(repeating: 16000, count: 2_304_000))
    #expect(try EdgeReader.read(Strip(image: image, frames: [frame])) == nil)
    #expect(try EdgeReader.read(Strip(image: image, frames: [frame, frame])) == nil)
  }

  @Test func halfFrameOCRRequiresConsistentNumbersAndMatchingCrops() throws {
    let frames = (0..<3).map {
      Frame(rect: CGRect(x: $0 * 320, y: 120, width: 300, height: 400))
    }
    let image = Raster(width: 1200, height: 640, pixels: Array(repeating: 16000, count: 2_304_000))
    let band = try #require(EdgeBand(Strip(image: image, frames: frames), side: 1))
    let hits = ["0A", "1", "1A"].enumerated().map {
      EdgeReader.TextHit(text: $1, confidence: 1, frame: $0, reversed: false)
    }
    let reading = try EdgeReading(
      frames: frames, band: band, marks: [], hits: hits, visionFailed: false)
    let initial = FilmLabel(stock: "TEST", first: 12)
    let result = reading.suggestion(for: frames, current: initial)
    #expect(result.first == 0)
    #expect(result.firstA == true)
    #expect(result.stock == initial.stock)
    #expect(result.format == .half)
    #expect(reading.automaticLabel(for: frames) == nil)
    #expect(reading.suggestion(for: Array(frames.dropLast()), current: initial).first == 12)
    let ambiguous = try EdgeReading(
      frames: frames, band: band, marks: [], hits: Array(hits.prefix(1)), visionFailed: false)
    #expect(ambiguous.firstTick == nil)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil))
  @MainActor func realFilmReadsStockAndNumberingFromEitherFrameOrder() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_ROLL"])
    let file = URL(fileURLWithPath: path).appendingPathComponent("GT-X900-2400.tif")
    let studio = Studio()
    try await studio.install(file)
    await studio.edgeTask?.value
    let strip = try #require(studio.strip)
    let reading = try #require(studio.edgeReading)
    let label = try #require(
      reading.automaticLabel(for: strip.frames),
      "DX \(reading.codeCount), Vision error \(reading.visionFailed)"
    )
    #expect(studio.filmLabel == label)
    #expect(label.stock == "KODAK PRO 100")
    #expect(label.first == 4)
    #expect(label.firstA != true)
    #expect(label.format == .full)
    #expect(label.reversed == true)
    #expect(label.dxCode == "96-15")
    let other = reading.suggestion(for: strip.frames.reversed(), current: FilmLabel())
    #expect(other.first == 4)
    #expect(other.reversed != true)
  }
}
