import Foundation
import Testing

@testable import Emulsion

struct FormatDetectionTests {
  private static let rolls: [FilmFormat] = [
    .panorama, .sixSix, .sixSeven, .sixEight, .sixNine, .sixTwelve, .sixSeventeen,
  ]

  // A negative in scanner coordinates. Rotating the artwork, rather than just
  // shifting rows, also tests recovery of sloped gaps between adjacent frames.
  private func roll(
    _ format: FilmFormat, horizontal: Bool, dpi: Int? = nil, tilt: Double = 0,
    count: Int = 2, cropped: Bool = false, holder: Bool = false
  ) -> Raster {
    let scale = dpi.map { Double($0) / 25.4 } ?? 4
    let breadth = holder ? format.aperture.height : format.filmWidth
    let gap = format.pitch - format.aperture.width
    let inset = cropped ? 0 : 6.0
    let length = Double(count) * format.pitch - gap
    let along = Int(((length + 2 * inset) * scale).rounded())
    let across = Int(((breadth + 2 * inset) * scale).rounded())
    let width = horizontal ? along : across
    let height = horizontal ? across : along
    var pixels = [UInt16](repeating: holder ? 0 : .max, count: width * height * 3)
    for v in 0..<along {
      for u in 0..<across {
        let a = (Double(v) + 0.5 - Double(along) / 2) / scale
        let b = (Double(u) + 0.5 - Double(across) / 2) / scale
        let distance = abs(b - tilt * a)
        let position = a + tilt * b + length / 2
        guard distance < breadth / 2, position >= inset * -0.5, position < length + inset / 2
        else { continue }
        if format == .panorama, (13...15.6).contains(distance),
          (position + 4.75).truncatingRemainder(dividingBy: 4.75) < 2
        {
          continue
        }
        let photo =
          position >= 0 && position < length && distance < format.aperture.height / 2
          && position.truncatingRemainder(dividingBy: format.pitch) < format.aperture.width
        let red: UInt16 = photo ? UInt16(13000 + (u * 11 + v * 17) % 4500) : 45000
        let offset = 3 * (horizontal ? u * width + v : v * width + u)
        pixels[offset] = red
        pixels[offset + 1] = red / 2
        pixels[offset + 2] = red / 3
      }
    }
    let resolution = dpi.map(Double.init)
    return Raster(
      width: width, height: height, pixels: pixels,
      dpi: ScanResolution(x: resolution, y: resolution))
  }

  @Test(arguments: rolls, [true, false])
  func separatesMeasuredGapsWithoutResolution(format: FilmFormat, horizontal: Bool) throws {
    let image = roll(format, horizontal: horizontal, tilt: horizontal ? 0.021 : -0.021)
    let result = StripDetector.detect(image, format: format)
    try #require(result.frames.count == 2)
    for frame in result.frames {
      let along = horizontal ? frame.rect.width : frame.rect.height
      let across = horizontal ? frame.rect.height : frame.rect.width
      #expect(abs(along / 4 - format.aperture.width) < 1.8)
      #expect(abs(across / 4 - format.aperture.height) < 1.3)
      #expect(!frame.partial)
    }
    #expect(abs(result.deskewSlope + 0.021) < 0.003)
  }

  @Test(arguments: rolls)
  func onlyOneNarrowSeparatorIsVisible(format: FilmFormat) throws {
    let image = roll(format, horizontal: false, cropped: true)
    let result = StripDetector.detect(image, format: format)
    #expect(result.frames.map(\.partial) == [false, false])
    #expect(result.frames.first?.rect.minY == 0)
    #expect(result.frames.last?.rect.maxY == CGFloat(image.height))
  }

  @Test func cannotInventFramesFromAspectOrIncompatibleSpacing() {
    let plain = Raster(width: 210, height: 1000, pixels: .init(repeating: 19000, count: 630000))
    let wrong = roll(.sixSix, horizontal: true, count: 4)
    for image in [plain, wrong] {
      let result = StripDetector.detect(image, format: .sixSeventeen)
      #expect(
        result.frames.map(\.rect) == [CGRect(x: 0, y: 0, width: image.width, height: image.height)])
      #expect(result.image.pixels == image.pixels)
    }
  }

  @Test func clippedTailStaysPartialEvenWhenTheFileHasAnUnrelatedPrintDPI() throws {
    let roll = roll(.sixNine, horizontal: false, count: 3, cropped: true)
    let height = roll.height - 100
    let image = Raster(
      width: roll.width, height: height, pixels: Array(roll.pixels.prefix(3 * roll.width * height)),
      dpi: ScanResolution(x: 300, y: 300))
    let result = StripDetector.detect(image, format: .sixNine)
    #expect(result.frames.map(\.partial) == [false, false, true])
    #expect(result.frames.last?.rect.maxY == CGFloat(height))
  }

  @Test(arguments: [FilmFormat.fourFive, .eightTen])
  func sheetsKeepAnIntactRasterEvenWithStripLikeDetail(format: FilmFormat) throws {
    let image = roll(.panorama, horizontal: true)
    let result = StripDetector.detect(image, format: format)
    #expect(
      result.frames.map(\.rect) == [CGRect(x: 0, y: 0, width: image.width, height: image.height)])
    #expect(result.image.pixels == image.pixels)
    let bounds = CGRect(x: 0, y: 0, width: 150, height: 43)
    let preview = try PreviewSheet(
      image, dpi: 75, mount: .glass, areas: [bounds], fullBorder: true, format: format)
    #expect(preview.regions == [bounds])
    #expect(!preview.hasUnsplitArea)
  }

  @Test(arguments: [75, 150], [true, false])
  func previewProjectsAperturesAndRespectsWholeStripMode(dpi: Int, horizontal: Bool) throws {
    let image = roll(.sixNine, horizontal: horizontal, dpi: dpi)
    #expect(BedDetector.regions(in: image, dpi: dpi).isEmpty)
    let areas = BedDetector.regions(in: image, dpi: dpi, format: .sixNine)
    try #require(areas.count == 1)
    let preview = try PreviewSheet(
      image, dpi: dpi, mount: .glass, areas: areas, format: .sixNine)
    #expect(preview.stripIndices == [0, 0])
    try #require(preview.regions.count == 2)
    for rect in preview.regions {
      #expect(areas[0].contains(rect))
      #expect((55...60).contains(min(rect.width, rect.height)))
      #expect((81...90).contains(max(rect.width, rect.height)))
    }
    let whole = try PreviewSheet(
      image, dpi: dpi, mount: .glass, areas: areas, separateFrames: false, format: .sixNine)
    #expect(whole.regions == areas)
    #expect(whole.stripIndices == [0])
  }

  @Test func mediumHolderUsesWideWindowAndPanoramaKeepsBothRails() throws {
    let medium = roll(.sixSix, horizontal: false, dpi: 75, holder: true)
    let areas = BedDetector.regions(in: medium, dpi: 75, mount: .holder, format: .sixSix)
    try #require(areas.count == 1)
    let proof = try PreviewSheet(medium, dpi: 75, mount: .holder, areas: areas, format: .sixSix)
    #expect(proof.regions.count == 2)
    let film = roll(.panorama, horizontal: true, dpi: 75)
    let boxes = BedDetector.regions(in: film, dpi: 75, format: .panorama)
    try #require(boxes.count == 1)
    let full = try PreviewSheet(
      film, dpi: 75, mount: .glass, areas: boxes, fullBorder: true, format: .panorama)
    #expect(full.regions.count == 2)
    #expect(full.regions.allSatisfy { abs($0.height - 38) < 0.001 && $0.width > 64 })
    let single = StripDetector.detect(
      roll(.panorama, horizontal: false, count: 1), format: .panorama)
    #expect(single.singleBorder != nil)
    #expect(single.singleHorizontal == false)
  }

  @Test(arguments: [FilmFormat.fourFive, .eightTen], [75, 150])
  func bedRecognizesOnlyTheChosenSheetSize(format: FilmFormat, dpi: Int) throws {
    let width = format == .fourFive ? 4 * dpi : 8 * dpi
    let height = format == .fourFive ? 5 * dpi : 10 * dpi
    var pixels = [UInt16](repeating: 16000, count: width * height * 3)
    for i in stride(from: 0, to: pixels.count, by: 3) { pixels[i] = 36000 }
    let image = Raster(width: width, height: height, pixels: pixels)
    let boxes = BedDetector.regions(in: image, dpi: dpi, format: format)
    try #require(boxes.count == 1)
    #expect(ScanMount.glass.contains(boxes[0]))
    #expect(abs(boxes[0].width - Double(width) * 25.4 / Double(dpi)) < 0.01)
    let other: FilmFormat = format == .fourFive ? .eightTen : .fourFive
    #expect(BedDetector.regions(in: image, dpi: dpi, format: other).isEmpty)
    #expect(BedDetector.regions(in: image, dpi: dpi, format: .sixSix).isEmpty)
  }
}
