import Foundation
import ImageIO
import Testing

@testable import Emulsion

struct CombinedPassTests {
  private let width = 72
  private let height = 48
  private let dpi = ScanResolution(x: 2400, y: 3200)
  private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString)
  private var first: URL { directory.appendingPathComponent("A.tif") }
  private var second: URL { directory.appendingPathComponent("B.tif") }
  private var infrared: URL { directory.appendingPathComponent("IR.tif") }

  private func exposure(shifted: Bool) -> Raster {
    var pixels: [UInt16] = []
    for y in 0..<height {
      for x in 0..<width {
        let u = shifted ? x - 2 : x
        let v = shifted ? y + 1 : y
        let cell = (u + 8) / 4 + (v + 8) / 4 * 32
        let tone = Int((1 + sin(Double(cell * cell * 21))) * 23_000) + 1_000
        for channel in 0..<3 {
          let value = u == 36 && v == 24 ? 500 : tone + channel * 700 + u + v
          pixels.append(UInt16(clamping: shifted ? value : 2 * value))
        }
      }
    }
    return Raster(width: width, height: height, pixels: pixels, dpi: dpi)
  }

  private func prepareScans(dust: Bool = true, extraRow: Bool = false, xDPI: Int = 2400) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    try RasterIO.write(exposure(shifted: false), to: first)
    try RasterIO.write(exposure(shifted: true), to: second)
    let rows = extraRow ? height + 1 : height
    var gray = Data(repeating: 200, count: width * rows)
    if dust { gray[24 * width + 36] = 40 }
    let provider = try #require(CGDataProvider(data: gray as CFData))
    let image = try #require(
      CGImage(
        width: width, height: rows, bitsPerComponent: 8, bitsPerPixel: 8,
        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    let dest = try #require(
      CGImageDestinationCreateWithURL(infrared as CFURL, "public.tiff" as CFString, 1, nil))
    let properties = [kCGImagePropertyDPIWidth: xDPI, kCGImagePropertyDPIHeight: 3200]
    CGImageDestinationAddImage(dest, image, properties as CFDictionary)
    try #require(CGImageDestinationFinalize(dest))
  }

  @Test func mergesExposuresBeforeRepairingOnTheFirstScanGrid() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    try prepareScans()
    let settings = InfraredSettings(protectEdges: false)
    let merged = try PassProcessor.process(first, second)
    let cleaned = try PassProcessor.clean(
      merged.image, infrared: RasterIO.read(infrared), settings: settings)
    let preview = try PassPreview(
      .init(first: first, other: second, mode: .combined, settings: settings, infrared: infrared))
    let result = preview.result
    #expect(result.mode == .combined)
    #expect(result.dx == 2 && result.dy == -1)
    #expect(result.recovered == merged.count && result.recovered > 0)
    #expect(result.count == 1)
    #expect(result.inspection?.repairs == [24 * width + 36])
    #expect(result.inspection?.region.kind == .entire)
    #expect(preview.infrared != nil && preview.repairs != nil)
    #expect(preview.merged != nil && result.canSave)
    let marker = try #require(preview.firstRepair)
    #expect(marker.x == 36.5 / 72 && marker.y == 24.5 / 48)
    #expect(!result.summary.isEmpty)
    #expect(result.image.pixels.elementsEqual(cleaned.image.pixels))
    #expect(!result.image.pixels.elementsEqual(merged.image.pixels))
  }

  @Test func savesMerged16BitTIFFEvenWhenIRFindsNoDefects() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    try prepareScans(dust: false)
    let preview = try PassPreview(
      .init(first: first, other: second, mode: .combined, infrared: infrared))
    #expect(preview.result.count == 0 && preview.result.recovered > 0)
    #expect(preview.firstRepair == nil)
    #expect(preview.result.canSave)
    let output = directory.appendingPathComponent("combined.tif")
    try preview.write(to: output)
    #expect(PassProcessor.compatible(output))
    let saved = try RasterIO.read(output)
    let merged = try PassProcessor.process(first, second)
    #expect(saved.dpi == dpi)
    #expect(saved.pixels.elementsEqual(merged.image.pixels))
    for input in [first, second, infrared] {
      #expect(throws: (any Error).self) { try preview.write(to: input) }
    }
  }

  @Test func rejectsMissingOrColorInfraredAndRepeatedInputs() throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    try prepareScans()
    let color = directory.appendingPathComponent("color.tif")
    try RasterIO.write(exposure(shifted: false), to: color)
    for channel: URL? in [nil, color, first, second] {
      #expect(throws: Scanner.Failure.self) {
        try PassPreview(.init(first: first, other: second, mode: .combined, infrared: channel))
      }
    }
    #expect(throws: Scanner.Failure.self) {
      try PassPreview(.init(first: first, other: first, mode: .combined, infrared: infrared))
    }
    let alias = directory.appendingPathComponent("alias.tif")
    try FileManager.default.linkItem(at: first, to: alias)
    #expect(throws: Scanner.Failure.self) {
      try PassPreview(.init(first: first, other: alias, mode: .combined, infrared: infrared))
    }
  }

  @Test @MainActor func probesBeforeRGBAndStopsOnFirstFailure() async throws {
    let pair = ScanPair(folder: directory, mode: .combined)
    let channel = try #require(pair.infrared)
    for stop in 1...5 {
      var calls = [URL]()
      do {
        try await pair.run(brightness: -1) { step, index, total in
          #expect(index == calls.count && total == 3)
          calls.append(step.url)
          if calls.count == stop { throw CancellationError() }
        }
        #expect(stop == 5)
      } catch is CancellationError {
        #expect(stop <= 4)
      }
      #expect(calls == Array([channel, pair.first, pair.second, channel].prefix(stop)))
    }
    let rgb = ScanPair(folder: directory, mode: .merge)
    var indices = [Int]()
    try await rgb.run(brightness: 0) { _, index, total in
      indices.append(index)
      #expect(total == 2)
    }
    #expect(indices == [1, 2])
  }

  @Test(arguments: [true, false])
  func rejectsInfraredWithDifferentGeometryOrResolution(extraRow: Bool) throws {
    defer { try? FileManager.default.removeItem(at: directory) }
    try prepareScans(extraRow: extraRow, xDPI: extraRow ? 2400 : 1200)
    #expect(throws: Scanner.Failure.self) {
      try PassPreview(.init(first: first, other: second, mode: .combined, infrared: infrared))
    }
  }
}
