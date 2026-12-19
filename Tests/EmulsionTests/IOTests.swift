import Foundation
import ImageIO
import Testing

@testable import Emulsion

struct IOTests {
  private let sample = Raster(
    width: 2, height: 2,
    pixels: [1, 257, 32000, 65535, 65534, 196, 67, 315, 59221, 4462, 9, 0]
  )

  @Test func tiffPreservesSamplesAndExistingFile() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).tiff")
    defer { try? FileManager.default.removeItem(at: file) }
    try RasterIO.write(sample, to: file)
    let original = try Data(contentsOf: file)
    let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
    let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    #expect(image.bitsPerComponent == 16)
    #expect(image.colorSpace?.name == CGColorSpace.sRGB)
    try checkResolution(file, x: nil, y: nil)
    #expect(try RasterIO.read(file).pixels == sample.pixels)
    #expect(throws: (any Error).self) { try RasterIO.write(sample, to: file) }
    #expect(try Data(contentsOf: file) == original)
  }

  @Test(arguments: 1...8)
  func normalizesTIFFOrientation(_ orientation: Int) throws {
    let order = [
      [1, 2, 3, 4, 5, 6], [3, 2, 1, 6, 5, 4],
      [6, 5, 4, 3, 2, 1], [4, 5, 6, 1, 2, 3],
      [1, 4, 2, 5, 3, 6], [4, 1, 5, 2, 6, 3],
      [6, 3, 5, 2, 4, 1], [3, 6, 2, 5, 1, 4],
    ]
    func rgb(_ id: Int) -> [UInt16] {
      [UInt16(id), UInt16(id * 1101), UInt16(65535 - id)]
    }
    let input = Raster(width: 3, height: 2, pixels: (1...6).flatMap(rgb))
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).tiff")
    defer { try? FileManager.default.removeItem(at: file) }
    let dest = try #require(
      CGImageDestinationCreateWithURL(file as CFURL, "public.tiff" as CFString, 1, nil))
    let metadata =
      [
        kCGImagePropertyOrientation: orientation,
        kCGImagePropertyDPIWidth: 2400, kCGImagePropertyDPIHeight: 3200,
      ] as CFDictionary
    CGImageDestinationAddImage(dest, try RasterIO.cgImage(input), metadata)
    try #require(CGImageDestinationFinalize(dest))
    let result = try RasterIO.read(file)
    #expect(result.width == (orientation > 4 ? 2 : 3))
    #expect(result.height == (orientation > 4 ? 3 : 2))
    #expect(result.pixels == order[orientation - 1].flatMap(rgb))
    let output = file.deletingPathExtension().appendingPathExtension("tif")
    defer { try? FileManager.default.removeItem(at: output) }
    try RasterIO.write(result, to: output)
    try checkResolution(output, x: orientation > 4 ? 3200 : 2400, y: orientation > 4 ? 2400 : 3200)
  }

  private func checkResolution(_ file: URL, x: Double?, y: Double?) throws {
    let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
    let properties = try #require(
      CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    #expect(properties[kCGImagePropertyDPIWidth] as? Double == x)
    #expect(properties[kCGImagePropertyDPIHeight] as? Double == y)
    if x != nil {
      let tiff = try #require(properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any])
      #expect(tiff[kCGImagePropertyTIFFResolutionUnit] as? Int == 2)
      #expect(tiff[kCGImagePropertyTIFFXResolution] as? Double == x)
      #expect(tiff[kCGImagePropertyTIFFYResolution] as? Double == y)
      #expect(tiff[kCGImagePropertyTIFFArtist] == nil)
    }
  }

  @Test(arguments: ["tiff", "jpg"], [-1, 0, 1, 2, 3])
  func preservesResolutionOfCroppedFrame(format: String, turns: Int) throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).tiff")
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(
      "\(UUID()).\(format)")
    defer {
      try? FileManager.default.removeItem(at: file)
      try? FileManager.default.removeItem(at: output)
    }
    let dest = try #require(
      CGImageDestinationCreateWithURL(file as CFURL, "public.tiff" as CFString, 1, nil))
    let metadata: [CFString: Any] = [
      kCGImagePropertyDPIWidth: 2400, kCGImagePropertyDPIHeight: 3200,
      kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFArtist: "Private"],
    ]
    CGImageDestinationAddImage(dest, try RasterIO.cgImage(sample), metadata as CFDictionary)
    try #require(CGImageDestinationFinalize(dest))
    let strip = StripDetector.detect(try RasterIO.read(file))
    let result = try ColorEngine.render(
      strip, frame: Frame(rect: CGRect(x: 0, y: 1, width: 2, height: 1)),
      adjust: Adjust(turns: turns, mirrored: true, negative: false), maxSide: 0)
    try RasterIO.write(result, to: output)
    let swapped = !turns.isMultiple(of: 2)
    try checkResolution(output, x: swapped ? 3200 : 2400, y: swapped ? 2400 : 3200)
    if format == "tiff" { #expect(try RasterIO.read(output).pixels == result.pixels) }
  }

  @Test func jpegRoundTrip() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).JPG")
    defer { try? FileManager.default.removeItem(at: file) }
    try RasterIO.write(sample, to: file)
    #expect(try Data(contentsOf: file).starts(with: [0xff, 0xd8]))
    #expect(try RasterIO.read(file).pixels.count == 12)
    try checkResolution(file, x: nil, y: nil)
  }

  @Test func rejectsMalformedRaster() {
    for width in [-1, 0, 1, Int.max] {
      #expect(throws: (any Error).self) {
        try RasterIO.cgImage(Raster(width: width, height: 1, pixels: []))
      }
    }
  }

  @Test func ignoresInvalidOrIncompleteResolution() {
    for invalid in [0, -1, 65536, Double.infinity, Double.nan] {
      #expect(ScanResolution(x: 2400, y: invalid) == nil)
      #expect(ScanResolution(x: invalid, y: 3200) == nil)
    }
    #expect(ScanResolution(x: nil, y: 3200) == nil)
    #expect(ScanResolution(x: 2400, y: nil) == nil)
  }

  @Test func ignoresUnitlessOrIncompleteTIFFDensity() {
    // ImageIO also exposes DPI keys when a TIFF only describes pixel aspect ratio,
    // or provides one axis and the decoder fills in the other.
    let unit = kCGImagePropertyTIFFResolutionUnit
    let xKey = kCGImagePropertyTIFFXResolution
    let yKey = kCGImagePropertyTIFFYResolution
    for tiff in [
      [unit: 1, xKey: 2400, yKey: 2400], [unit: 4, xKey: 2400, yKey: 2400],
      [unit: 2, xKey: 2400], [unit: 2, yKey: 2400],
    ] {
      let properties: [CFString: Any] = [
        kCGImagePropertyDPIWidth: 2400.0, kCGImagePropertyDPIHeight: 2400.0,
        kCGImagePropertyTIFFDictionary: tiff,
      ]
      #expect(ScanResolution(properties: properties) == nil)
    }
  }

  @Test func doesNotLabelDownsampledPreviewsWithScannerResolution() throws {
    let image = Raster(width: 2, height: 2, pixels: sample.pixels, dpi: .init(x: 2400, y: 2400))
    let strip = StripDetector.detect(image)
    let frame = try #require(strip.frames.first)
    let preview = try ColorEngine.render(strip, frame: frame, adjust: Adjust(), maxSide: 1)
    #expect(preview.dpi == nil)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_DPI_FIXTURE"] != nil))
  func preservesScannerDPIThroughStripProcessing() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_DPI_FIXTURE"])
    let strip = StripDetector.detect(try RasterIO.read(URL(fileURLWithPath: path)))
    try #require(strip.frames.count > 1)
    let frame = try #require(strip.frames.first)
    let rendered = try ColorEngine.render(strip, frame: frame, adjust: Adjust(turns: 1), maxSide: 0)
    for format in ["tiff", "jpg"] {
      let file = FileManager.default.temporaryDirectory.appendingPathComponent(
        "\(UUID()).\(format)")
      defer { try? FileManager.default.removeItem(at: file) }
      try RasterIO.write(rendered, to: file)
      try checkResolution(file, x: 2400, y: 2400)
      let result = try RasterIO.read(file)
      #expect(result.dpi == ScanResolution(x: 2400, y: 2400))
      if format == "tiff" {
        let identical = result.pixels == rendered.pixels
        #expect(identical)
      }
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_IO_FIXTURE"] != nil))
  func originalStrip() throws {
    guard let path = ProcessInfo.processInfo.environment["EMULSION_IO_FIXTURE"] else { return }
    let file = URL(fileURLWithPath: path)
    let strip = try RasterIO.read(file)
    #expect(strip.width == 2206 && strip.height == 10408)
    let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
    // This scanner file stores packed little-endian RGB starting at byte 8.
    let equal = strip.pixels.withUnsafeBytes { raw in
      bytes.withUnsafeBytes { data in
        guard data.count >= 8 + raw.count, let a = data.baseAddress, let b = raw.baseAddress else {
          return false
        }
        return memcmp(a + 8, b, raw.count) == 0
      }
    }
    #expect(equal)
  }
}
