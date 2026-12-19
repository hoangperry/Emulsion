import Foundation
import ImageIO
import Testing

@testable import Emulsion

struct PassTests {
  private let width = 144
  private let height = 96
  private let dpi = ScanResolution(x: 2400, y: 3200)

  private func raster(_ value: (Int, Int, Int) -> UInt16) -> Raster {
    var pixels: [UInt16] = []
    for y in 0..<height {
      for x in 0..<width {
        for c in 0..<3 { pixels.append(value(x, y, c)) }
      }
    }
    return Raster(width: width, height: height, pixels: pixels, dpi: dpi)
  }

  private func scene(dx: Int = 0, dy: Int = 0, bright: Bool = false, seed: Int = 21) -> Raster {
    raster { x, y, c in
      let cell = (x - dx + 16) / 6 + ((y - dy + 16) / 5) * 40
      let base = Int((1 + sin(Double(cell * cell * seed))) * 28_000)
      let value = base + 1000 * c + y - dy + x - dx + 400
      return UInt16(clamping: bright ? 2 * value : value - 2400)
    }
  }

  @Test(arguments: [[3, -2], [-4, 4], [0, 0]])
  func alignsAndCombinesBothEndsOfTheRange(offset: [Int]) throws {
    let dx = offset[0]
    let dy = offset[1]
    let first = scene(bright: true)
    let second = scene(dx: dx, dy: dy)
    let result = try PassProcessor.merge(first, second)
    #expect(result.dx == dx && result.dy == dy)
    #expect(result.image.dpi == dpi)
    #expect(result.image.width == width && result.image.height == height)
    var highs = Set<UInt16>()
    var lows = Set<UInt16>()
    var borderMatches = true
    for i in first.pixels.indices {
      let x = i / 3 % width + dx
      let y = i / 3 / width + dy
      let value = result.image.pixels[i]
      if !(0..<width).contains(x) || !(0..<height).contains(y) {
        borderMatches = borderMatches && value == first.pixels[i]
      } else if first.pixels[i] == .max {
        highs.insert(value)
      } else if second.pixels[(y * width + x) * 3 + i % 3] == 0 {
        lows.insert(value)
      }
    }
    #expect(borderMatches)
    #expect(highs.count > 100 && !highs.contains(.max))
    #expect(lows.count > 100 && !lows.contains(0))
    #expect(result.count > 100 && !result.summary.isEmpty)
  }

  @Test func rejectsUnrelatedAndInsufficientlyDetailedPasses() {
    let first = scene()
    let flat = raster { _, _, _ in 25000 }
    let broken = Raster(width: Int.max, height: 2, pixels: [])
    let wrongDPI = Raster(
      width: width, height: height, pixels: first.pixels, dpi: .init(x: 1200, y: 1200))
    let swapped = Raster(width: height, height: width, pixels: first.pixels, dpi: dpi)
    for candidate in [scene(seed: 99), flat, broken, wrongDPI, swapped] {
      #expect(throws: (any Error).self) { try PassProcessor.merge(first, candidate) }
    }
    #expect(throws: (any Error).self) { try PassProcessor.merge(flat, flat) }
    #expect(throws: (any Error).self) { try PassProcessor.clean(first, infrared: wrongDPI) }
    #expect(throws: (any Error).self) { try PassProcessor.clean(first, infrared: swapped) }
  }

  private func damaged(_ x: Int, _ y: Int) -> Bool {
    ((41...43).contains(x) && (50...52).contains(y)) || (x == 85 && (20...58).contains(y))
  }

  @Test func infraredRepairsIsolatedDustAndScratchOnlyInsideMask() throws {
    let original = raster { x, y, c in
      if x == 105 { return 200 }
      return UInt16(21000 + x * 10 + y * 20 + c * 700)
    }
    let damagedScan = raster { x, y, c in
      damaged(x, y) ? 1000 : original.pixels[3 * (y * width + x) + c]
    }
    let infrared = raster { x, y, _ in
      if x < 20 { return 19000 }
      return damaged(x, y) ? 8500 : 47000
    }
    let result = try PassProcessor.clean(damagedScan, infrared: infrared)
    #expect(result.count == 48)
    #expect(result.image.dpi == dpi)
    let equal = result.image.pixels == original.pixels
    #expect(equal)
    #expect(!result.summary.isEmpty)
    let blank = raster { _, _, _ in 46000 }
    let clear = try PassProcessor.clean(damagedScan, infrared: blank)
    #expect(clear.count == 0)
    #expect(clear.image.pixels == damagedScan.pixels)
    #expect(throws: (any Error).self) { try PassProcessor.clean(damagedScan, infrared: scene()) }
    let dense = raster { x, _, _ in x.isMultiple(of: 2) ? 7000 : 50000 }
    #expect(throws: (any Error).self) { try PassProcessor.clean(damagedScan, infrared: dense) }
  }

  @Test func checksTIFFFormatAndWritesNew16BitResult() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let first = directory.appendingPathComponent("A.tif")
    let second = directory.appendingPathComponent("B.tiff")
    let output = directory.appendingPathComponent("result.tif")
    let jpeg = directory.appendingPathComponent("color.jpg")
    let infrared = directory.appendingPathComponent("ir.tiff")
    try RasterIO.write(scene(), to: first)
    try RasterIO.write(scene(dx: 2, dy: -3, bright: true), to: second)
    try RasterIO.write(scene(), to: jpeg)
    try saveInfrared(to: infrared)
    let result = try PassProcessor.process(first, second)
    #expect(result.dx == 2 && result.dy == -3)
    let proof = try PassPreview(.init(first: first, other: second, mode: .merge))
    #expect(proof.repairs == nil)
    #expect(proof.processed.fit.width == width && proof.original.detail.height == height)
    try proof.write(to: output)
    let read = try RasterIO.read(output)
    #expect(read.dpi == dpi)
    #expect(read.pixels == result.image.pixels)
    #expect(throws: (any Error).self) { try proof.write(to: first) }
    #expect(throws: (any Error).self) {
      try proof.write(to: directory.appendingPathComponent("x.jpg"))
    }
    #expect(throws: (any Error).self) { try PassProcessor.process(first, first) }
    #expect(throws: (any Error).self) { try PassProcessor.process(first, jpeg) }
    #expect(throws: (any Error).self) { try PassProcessor.process(first, second, mode: .infrared) }
    #expect(throws: (any Error).self) { try PassProcessor.process(first, infrared) }
    let clean = try PassPreview(.init(first: first, other: infrared, mode: .infrared))
    #expect(clean.result.count == 48 && clean.repairs != nil)
  }

  private func saveInfrared(to url: URL) throws {
    let dest = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, "public.tiff" as CFString, 1, nil))
    let data = Data((0..<(width * height)).map { damaged($0 % width, $0 / width) ? 40 : 200 })
    let provider = try #require(CGDataProvider(data: data as CFData))
    let image = try #require(
      CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent))
    CGImageDestinationAddImage(dest, image, nil)
    try #require(CGImageDestinationFinalize(dest))
  }

  @Test func respondsToCancellation() async {
    let first = scene()
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try PassProcessor.merge(first, first)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }
}
