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

  @Test func protectsSingleScanBordersWhenNoStripIsDetected() throws {
    let dots = [10 * width + 60, 45 * width + 10, 45 * width + 70, 88 * width + 50]
    let rgb = raster { x, y, _ in dots.contains(y * width + x) ? 2_000 : 25_000 }
    let channelData = raster { x, y, _ in dots.contains(y * width + x) ? 6_000 : 50_000 }
    let result = try PassProcessor.clean(rgb, infrared: channelData)
    #expect(result.count == 1)
    #expect(result.focus == dots[2])
    var expected = rgb.pixels
    for c in 0..<3 { expected[3 * dots[2] + c] = 25_000 }
    #expect(result.image.pixels.elementsEqual(expected))
    #expect(result.inspection?.region.kind == .center)
    let entire = try PassProcessor.clean(
      rgb, infrared: channelData, settings: .init(protectEdges: false))
    #expect(entire.inspection?.region.kind == .entire)
    #expect(entire.count == 4)
    #expect(rgb.pixels[3 * dots[2]] == 2_000)
  }

  @Test func sensitivityChangesDetectionAndNeverScalesTheRGBScan() throws {
    let rgb = raster { x, y, _ in
      y == 45 && [40, 70, 90].contains(x) ? 1_000 : 26_000
    }
    let channelData = raster { x, y, _ in
      if y == 45 {
        if x == 40 { return 32_000 }
        if x == 70 { return 38_000 }
        if x == 90 { return 43_000 }
      }
      return 50_000
    }
    for (sensitivity, expected) in [(InfraredSensitivity.low, 1), (.normal, 2), (.high, 3)] {
      let result = try PassProcessor.clean(
        rgb, infrared: channelData, settings: .init(sensitivity: sensitivity))
      let inspection = try #require(result.inspection)
      #expect(inspection.brightness == 76)
      #expect(result.count == expected)
      #expect(inspection.repairs == [40, 70, 90].prefix(expected).map { 45 * width + $0 })
      #expect(
        result.image.pixels.filter { $0 == 26_000 }.count == rgb.pixels.count - (3 - expected) * 3)
    }
  }

  @Test func rejectsDenseOrDarkInfraredEvenWhenTheBedIsBright() {
    let source = raster { _, _, _ in 21_000 }
    let dark = raster { x, y, _ in
      (24..<120).contains(x) && (16..<80).contains(y) ? 0 : 50_000
    }
    let dense = raster { x, y, _ in
      if (24..<120).contains(x) && (16..<80).contains(y) && x.isMultiple(of: 12) {
        return 8_000
      }
      return 50_000
    }
    for channel in [dark, dense] {
      #expect(throws: Scanner.Failure.self) {
        try PassProcessor.clean(source, infrared: channel)
      }
    }
  }

  @Test(arguments: [true, false])
  func preservesSkewedRebatesAndGapsOnTheOriginalPixelGrid(horizontal: Bool) throws {
    let w = horizontal ? 440 : 180
    let h = horizontal ? 180 : 440
    var rgb = [UInt16](repeating: .max, count: w * h * 3)
    for y in 0..<h {
      for x in 0..<w {
        let along = horizontal ? x : y
        let across = horizontal ? y : x
        let u = Double(across - 90)
        let v = Double(along - 220)
        let distance = abs(u - 0.08 * v)
        let position = Double(along) + 0.08 * u
        guard distance < 65, position >= 8 else { continue }
        let phase = (position - 8).truncatingRemainder(dividingBy: 140)
        if distance > 48 && distance < 56 && along % 18 < 8 { continue }
        let photo = distance < 44 && phase >= 5 && phase < 135
        for c in 0..<3 { rgb[3 * (y * w + x) + c] = photo ? 15_000 : 37_000 }
      }
    }
    let dots = [(47, 126), (392, 50), (148, 90), (80, 75), (362, 100)]
    var channelData = [UInt16](repeating: 54_000, count: rgb.count)
    var expected = rgb
    for (along, across) in dots {
      let i = horizontal ? across * w + along : along * w + across
      for c in 0..<3 {
        rgb[3 * i + c] = 2_000
        channelData[3 * i + c] = 2_000
        if along < 60 || along > 380 || along == 148 { expected[3 * i + c] = 2_000 }
      }
    }
    let result = try PassProcessor.clean(
      Raster(width: w, height: h, pixels: rgb),
      infrared: Raster(width: w, height: h, pixels: channelData))
    #expect(result.count == 2)
    #expect(result.inspection?.region.kind == .frames(3))
    #expect(result.image.pixels.elementsEqual(expected))
  }

}

extension PassTests {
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
    #expect(proof.infrared == nil)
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
    try verifyInfrared(first: first, infrared: infrared, directory: directory)
  }

  private func verifyInfrared(first: URL, infrared: URL, directory: URL) throws {
    let originalInfrared = try Data(contentsOf: infrared)
    let clean = try PassPreview(.init(first: first, other: infrared, mode: .infrared))
    #expect(clean.result.count == 48 && clean.repairs != nil)
    let channel = try #require(clean.infrared)
    let repairs = try #require(clean.repairs)
    #expect(channel.fit.width == width && channel.detail.height == height)
    for proof in [repairs.fit, repairs.detail] {
      let view = try RasterIO.unpack(proof, metadata: [:])
      let offset = 3 * (50 * width + 41)
      #expect(Array(view.pixels[offset..<(offset + 3)]) == [65535, 500, 42000])
      #expect(view.pixels[0] < clean.result.image.pixels[0])
    }
    let saved = directory.appendingPathComponent("clean.tiff")
    try clean.write(to: saved)
    #expect(try RasterIO.read(saved).pixels == clean.result.image.pixels)
    #expect(try RasterIO.read(first).pixels == scene().pixels)
    #expect(throws: (any Error).self) { try clean.write(to: infrared) }
    #expect(try Data(contentsOf: infrared) == originalInfrared)
    let deep = directory.appendingPathComponent("gray16.tiff")
    try saveInfrared(to: deep, depth: 16)
    let fromDeep = try PassProcessor.process(first, deep, mode: .infrared)
    #expect(fromDeep.inspection?.repairs == clean.result.inspection?.repairs)
  }

  private func saveInfrared(to url: URL, depth: Int = 8) throws {
    let dest = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, "public.tiff" as CFString, 1, nil))
    let gray = (0..<(width * height)).map { damaged($0 % width, $0 / width) ? UInt8(40) : 200 }
    let data = depth == 8 ? Data(gray) : gray.map { UInt16($0) * 257 }.withUnsafeBytes { Data($0) }
    let provider = try #require(CGDataProvider(data: data as CFData))
    let image = try #require(
      CGImage(
        width: width, height: height, bitsPerComponent: depth, bitsPerPixel: depth,
        bytesPerRow: width * depth / 8, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: depth == 8 ? [] : .byteOrder16Little, provider: provider, decode: nil,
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
