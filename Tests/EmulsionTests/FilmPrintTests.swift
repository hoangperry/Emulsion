import CoreGraphics
import Foundation
import Testing

@testable import Emulsion

@Suite(.serialized)
struct FilmPrintTests {
  private func proof(negative: Bool, indices: [Int] = [0, 1]) throws -> ContactSheet {
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 36, height: 24))
    let scan = Raster(width: 36, height: 24, pixels: Array(repeating: 30000, count: 36 * 72))
    let frames = [frame, frame, frame]
    let base = FilmBase(red: 39064, green: 24000, blue: 18000)
    return try ContactSheet(
      strip: Strip(image: scan, frames: frames), frames: frames,
      edits: frames.map { _ in Adjust(filmBase: base) }, indices: indices,
      negative: negative, style: .filmstrip)
  }

  @Test func croppedExposuresKeepThePerforationPitch() throws {
    for (aspect, count) in [(1.56, 8), (0.75, 4), (0.68, 4)] {
      let grid = try ContactSheetLayout(aspects: [aspect, aspect], style: .filmstrip)
      let band = try #require(grid.strips.first)
      #expect(abs(band.width / grid.pitch - CGFloat(2 * count)) < 0.001)
      #expect(abs(band.height / grid.pitch - 35 / 4.75) < 0.001)
      #expect(abs(grid.boxes[0].width / grid.boxes[0].height - aspect) < 0.001)
    }
  }

  @Test(arguments: [true, false])
  func bothRowsUseRoundedKSPerforationsAtTheMeasuredSpacing(negative: Bool) throws {
    let sheet = try proof(negative: negative)
    let print = try sheet.render(title: "")
    let bytes = try #require(print.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(bytes))
    let band = try #require(sheet.layout.strips.first)
    let step = sheet.layout.pitch
    func open(_ x: CGFloat, _ y: CGFloat) -> Bool {
      pixels[Int(y) * print.bytesPerRow + Int(x) * 4 + 1] > 210
    }
    let millimeter = step / 4.75
    for y in [band.minY + millimeter * 3.405, band.maxY - millimeter * 3.405] {
      for i in 0..<16 {
        let x = band.minX + (CGFloat(i) + 0.5) * step
        // Across the strip the hole is taller. The sides are straight
        // almost to the corners, then turn through a small fillet.
        #expect(open(x, y - 1.30 * millimeter) && open(x, y + 1.30 * millimeter))
        #expect(!open(x, y - 1.49 * millimeter) && !open(x, y + 1.49 * millimeter))
        #expect(open(x + 0.90 * millimeter, y) && open(x - 0.90 * millimeter, y))
        #expect(!open(x + 1.09 * millimeter, y) && !open(x - 1.09 * millimeter, y))
        #expect(open(x + 0.82 * millimeter, y + 1.08 * millimeter))
        #expect(!open(x + 0.96 * millimeter, y + 1.35 * millimeter))
      }
    }
  }

  @Test func renderedBarcodesCanBeReadBackAndRequireFilmMetadata() throws {
    let sheet = try proof(negative: true)
    var label = FilmLabel(stock: "KODAK PRO 100", first: 4)
    let band = try #require(sheet.layout.strips.first)
    let unknown = try sheet.render(title: "", label: label)
    #expect(try marks(unknown, in: band).isEmpty)
    label.dxCode = "96-15"
    let page = try sheet.render(title: "", label: label)
    let read = try marks(page, in: band)
    #expect(read.allSatisfy { $0.code.dxCode == "96-15" && !$0.reversed })
    // As on the reference strip, only the three inner symbols are complete.
    // The fourth sits across the cut at the end of a strip.
    #expect(read.compactMap(\.code.tick) == [7, 8, 9])
    label.first = 5
    label.descending = true
    let reverse = try marks(sheet.render(title: "", label: label), in: band)
    #expect(reverse.allSatisfy { $0.code.dxCode == "96-15" && $0.reversed })
    #expect(reverse.compactMap(\.code.tick) == [9, 8, 7])
  }

  @Test func explicitHalfFrameOverridesCropGeometryAndUsesTheASuffix() throws {
    let sheet = try proof(negative: true)
    let half = ContactSheetLayout(film: [1.5, 1.5], format: .half)
    let label = FilmLabel(first: 4, firstA: true, format: .half, dxCode: "96-15")
    let page = try sheet.render(title: "", label: label)
    #expect(page.height == half.height)
    let band = try #require(half.strips.first)
    #expect(abs(half.filmCell(at: 0).width / half.pitch - 4) < 0.001)
    #expect(try marks(page, in: band).compactMap(\.code.tick) == [9])
  }

  @Test func codeAcrossASpliceBelongsToThePrintedFrameEvenIfAFrameWasSkipped() throws {
    let sheet = try proof(negative: true, indices: [0, 2])
    let label = FilmLabel(first: 4, dxCode: "96-15")
    let page = try sheet.render(title: "", label: label)
    let band = try #require(sheet.layout.strips.first)
    #expect(try marks(page, in: band).compactMap(\.code.tick) == [7, 8, 11])
  }

  @Test func dxEncodingRejectsUnrepresentableFramesAndMissingOrInvalidCodes() throws {
    let label = FilmLabel(dxCode: "112-1")
    let bits = try #require(EdgeCode.printBits(label: label, tick: 21))
    #expect(bits == "1010101110000000010010101010101".map { $0 == "1" })
    let decoded = try #require(EdgeCode(bits: bits))
    #expect(decoded.tick == 21 && decoded.dxCode == "112-1")
    #expect(EdgeCode.printBits(label: label, tick: -1) == nil)
    #expect(EdgeCode.printBits(label: label, tick: 124) == nil)
    #expect(EdgeCode.printBits(label: FilmLabel(dxCode: "128-16"), tick: 21) == nil)
    #expect(EdgeCode.printBits(label: FilmLabel(stock: "KODAK PRO 100"), tick: 21) == nil)
  }

  @Test func originalScannedEdgesAreNeverOverprinted() throws {
    let frames = [10, 390].map { x in Frame(rect: CGRect(x: x, y: 59, width: 360, height: 232)) }
    var rgb = Array(repeating: UInt16(25000), count: 760 * 350 * 3)
    for y in [30, 31, 32, 317, 318, 319] {
      for x in 0..<760 where (14..<34).contains(x % 47) {
        let offset = (y * 760 + x) * 3
        rgb[offset + 1] = 65535
        rgb[offset + 2] = 65535
      }
    }
    let scan = Strip(image: Raster(width: 760, height: 350, pixels: rgb), frames: frames)
    let sheet = try ContactSheet(
      strip: scan, frames: frames, edits: [Adjust(), Adjust()], indices: [0, 1],
      negative: true, style: .filmstrip, scannedEdges: true)
    let label = FilmLabel(first: 8, descending: true, format: .half, dxCode: "96-15")
    let original = try sheet.render(title: "Scan")
    let marked = try sheet.render(title: "Scan", label: label)
    let a = try #require(original.dataProvider?.data)
    let b = try #require(marked.dataProvider?.data)
    #expect((a as Data) == (b as Data))
  }

  // Feed the lower rebate back into the scanner's actual two-track reader.
  private func marks(_ page: CGImage, in band: CGRect) throws -> [EdgeMark] {
    let bytes = try #require(page.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(bytes))
    let width = Int(band.width)
    let height = Int(band.height)
    var rgb = Array(repeating: UInt16(0), count: width * height * 3)
    for y in (height - height / 12)..<height {
      let row = (Int(band.minY) + y) * page.bytesPerRow + Int(band.minX) * 4
      for x in 0..<width {
        rgb[(y * width + x) * 3 + 1] = UInt16(pixels[row + x * 4 + 1]) * 257
      }
    }
    let frame = Frame(
      rect: CGRect(x: 0, y: 0.167 * band.height, width: 1, height: 0.666 * band.height))
    let scan = Strip(image: Raster(width: width, height: height, pixels: rgb), frames: [frame])
    return try #require(EdgeBand(scan, side: -1)).barcodes()
  }
}
