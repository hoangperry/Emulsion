import Foundation
import Testing

@testable import Emulsion

struct BedDetectorTests {
  private struct Preview {
    let dpi: Int
    let width: Int
    let height: Int
    var pixels: [UInt16]
    var image: Raster { Raster(width: width, height: height, pixels: pixels) }

    init(dpi: Int) {
      self.dpi = dpi
      width = 8 * dpi
      height = 10 * dpi
      pixels = .init(repeating: .max, count: width * height * 3)
    }

    mutating func paint(_ rect: CGRect, tilt: Double = 0, neutral: Bool = false) {
      let unit = 25.4 / Double(dpi)
      let horizontal = rect.width > rect.height
      let length = horizontal ? rect.width : rect.height
      let breadth = horizontal ? rect.height : rect.width
      for v in 0..<Int((length / unit).rounded()) {
        let offset = tilt * Double(v) * unit
        let left = Int(((rect.minX + (horizontal ? 0 : offset)) / unit).rounded())
        let top = Int(((rect.minY + (horizontal ? offset : 0)) / unit).rounded())
        for u in 0..<Int((breadth / unit).rounded()) {
          let x = left + (horizontal ? v : u)
          let y = top + (horizontal ? u : v)
          guard x >= 0, y >= 0, x < width, y < height else { continue }
          let edge = min(Double(u) * unit, breadth - Double(u) * unit)
          let phase = Double(v) * unit
          if !neutral, (1.2...3.3).contains(edge),
            phase.truncatingRemainder(dividingBy: 4.75) < 2
          {
            continue
          }
          let dark = edge > 5 && phase.truncatingRemainder(dividingBy: 38) > 2
          let red: UInt16 = dark ? 12000 : 41000
          let i = (y * width + x) * 3
          pixels[i] = red
          pixels[i + 1] = neutral ? red : red / 2
          pixels[i + 2] = neutral ? red : red / 3
        }
      }
    }
  }

  @Test(arguments: [75, 150])
  func includesSkewedStripAndClampsBottom(dpi: Int) throws {
    var preview = Preview(dpi: dpi)
    preview.paint(CGRect(x: 101, y: 35, width: 35, height: 220), tilt: -0.035)
    preview.paint(CGRect(x: 143, y: 100, width: 1, height: 2))
    let found = BedDetector.regions(in: preview.image, dpi: dpi)
    #expect(found.count == 1)
    let rect = try #require(found.first)
    #expect((88...91).contains(rect.minX))
    #expect((30...32).contains(rect.minY))
    #expect((139...141).contains(rect.maxX))
    #expect(abs(rect.maxY - 254) < 0.001)
    #expect(throws: Never.self) { try Scanner.arguments(dpi: 1200, rect: rect) }
  }

  @Test(arguments: [75, 150])
  func separatesParallelAndHorizontalStrips(dpi: Int) throws {
    var preview = Preview(dpi: dpi)
    preview.paint(CGRect(x: 0, y: 22, width: 35, height: 124))
    preview.paint(CGRect(x: 44, y: 26, width: 35, height: 148))
    preview.paint(CGRect(x: 12, y: 204, width: 193, height: 35), tilt: 0.04)
    let found = BedDetector.regions(in: preview.image, dpi: dpi)
    #expect(found.count == 3)
    let left = try #require(found.first { $0.minX == 0 })
    #expect((38...40).contains(left.width))
    let middle = try #require(found.first { $0.minX > 35 })
    #expect((39...41).contains(middle.minX))
    #expect((177...179).contains(middle.maxY))
    let horizontal = try #require(found.first { $0.width > $0.height })
    #expect((7...9).contains(horizontal.minX))
    #expect(abs(horizontal.maxX - 203.2) < 0.001)
    #expect((199...201).contains(horizontal.minY))
    #expect((249...252).contains(horizontal.maxY))
  }

  @Test func rejectsBlankDustFixturesAndWrongWidths() {
    var preview = Preview(dpi: 75)
    #expect(BedDetector.regions(in: preview.image, dpi: 75).isEmpty)
    preview.paint(CGRect(x: 6, y: 2, width: 35, height: 100), neutral: true)
    preview.paint(CGRect(x: 60, y: 10, width: 0.7, height: 0.7))
    preview.paint(CGRect(x: 80, y: 0, width: 8, height: 225))
    preview.paint(CGRect(x: 95, y: 0, width: 55, height: 160))
    preview.paint(CGRect(x: 160, y: 8, width: 25, height: 25))
    #expect(BedDetector.regions(in: preview.image, dpi: 75).isEmpty)
  }

  @Test(arguments: [75, 150])
  func holderRecognizesNarrowWindowsAndClipsToItsBed(dpi: Int) throws {
    var preview = Preview(dpi: dpi)
    preview.paint(CGRect(x: 2.5, y: 16, width: 25, height: 231))
    preview.paint(CGRect(x: 62, y: 16, width: 25, height: 115))
    preview.paint(CGRect(x: 123, y: 16, width: 25, height: 191))
    #expect(BedDetector.regions(in: preview.image, dpi: dpi).isEmpty)
    let areas = BedDetector.regions(in: preview.image, dpi: dpi, mount: .holder)
    try #require(areas.count == 3)
    #expect(areas[0].minX == 0)
    #expect(abs(areas[0].maxY - 246.38) < 0.001)
    #expect(abs(areas[1].midX - 74.5) < 0.4)
    #expect(abs(areas[1].width - 34.7) < 0.1)
    #expect(abs(areas[2].maxX - 149.86) < 0.001)
    #expect(areas.allSatisfy { ScanArea.fits($0, dpi: 1200, mount: .holder) })
  }

  @Test func followsOrangeFilmEdgesAcrossNeutralFrames() throws {
    var preview = Preview(dpi: 75)
    preview.paint(CGRect(x: 14, y: 0, width: 35, height: 152))
    for y in [2, 40, 78, 116] {
      preview.paint(CGRect(x: 19, y: y, width: 25, height: 36), neutral: true)
    }
    let found = BedDetector.regions(in: preview.image, dpi: 75)
    #expect(found.count == 1)
    let region = try #require(found.first)
    #expect(region.minY == 0)
    #expect((42...44).contains(region.width))
    #expect((155...157).contains(region.height))
  }

  @Test func rejectsUnsupportedResolutionAndMalformedPixels() {
    let image = Preview(dpi: 75).image
    #expect(BedDetector.regions(in: image, dpi: 0).isEmpty)
    let malformed = Raster(width: 600, height: 750, pixels: [0])
    #expect(BedDetector.regions(in: malformed, dpi: 75).isEmpty)
  }

  @Test func coversPaleEdgeOfTiltedStrip() throws {
    var preview = Preview(dpi: 75)
    preview.paint(CGRect(x: 105, y: 30, width: 35, height: 224), tilt: -0.055)
    for y in 0..<preview.height {
      for x in 390..<preview.width {
        let index = (y * preview.width + x) * 3
        if preview.pixels[index] != .max { preview.pixels[index] = preview.pixels[index + 1] }
      }
    }
    let region = try #require(BedDetector.regions(in: preview.image, dpi: 75).first)
    #expect(region.maxX >= 141)
    #expect(region.minX > 86)
  }

  @Test func detectsClippingOnFilmButIgnoresWhiteBed() throws {
    var preview = Preview(dpi: 75)
    preview.paint(CGRect(x: 100, y: 30, width: 35, height: 210))
    #expect(!BedDetector.hasRedClipping(preview.image))
    for index in stride(from: 0, to: preview.pixels.count, by: 3)
    where preview.pixels[index] > 40000 {
      preview.pixels[index] = .max
    }
    #expect(BedDetector.hasRedClipping(preview.image))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_SCAN_FIXTURES"] != nil))
  func detectsClippedRemountPreview() throws {
    guard let path = ProcessInfo.processInfo.environment["EMULSION_SCAN_FIXTURES"] else { return }
    let folder = URL(fileURLWithPath: path)
    let original = try RasterIO.read(folder.appendingPathComponent("capture-75.tif"))
    let remounted = try RasterIO.read(folder.appendingPathComponent("anr-preview.tif"))
    #expect(!BedDetector.hasRedClipping(original))
    #expect(BedDetector.hasRedClipping(remounted))
    let area = try #require(BedDetector.regions(in: remounted, dpi: 75).first)
    #expect(area.maxX >= 139)
  }
}
