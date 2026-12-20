import CoreGraphics
import Foundation
import Testing

@testable import Emulsion

struct ScannedFilmTests {
  @Test func labelsUseOriginalIndicesAndManualBaseOverridesAutomaticColor() throws {
    let area = Frame(rect: CGRect(x: 0, y: 0, width: 4, height: 3))
    let scan = Strip(
      image: Raster(width: 4, height: 3, pixels: Array(repeating: 30000, count: 36)), frames: [area]
    )
    let base = FilmBase(red: 39100, green: 24000, blue: 18000)
    let edits = [Adjust(filmBase: base)]
    #expect(!ScannedFilm.available(strip: scan, frames: [area], edits: edits, indices: [0]))
    #expect(throws: (any Error).self) {
      try ContactSheet(
        strip: scan, frames: [area], edits: edits, indices: [0],
        negative: true, style: .filmstrip, scannedEdges: true)
    }
    let sheet = try ContactSheet(
      strip: scan, frames: [area], edits: edits, indices: [0],
      negative: true, style: .filmstrip)
    #expect(sheet.base == base)
    let label = FilmLabel(stock: "TEST 100", first: 4, descending: false)
    let image = try sheet.render(title: "Test", label: label)
    let data = try #require(image.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(data))
    let rail = try #require(sheet.layout.strips.first)
    let i = Int(rail.midY) * image.bytesPerRow + (Int(rail.minX) + 4) * 4
    for (channel, value) in [base.red, base.green, base.blue].enumerated() {
      #expect(abs(Int(pixels[i + channel]) - Int(value) / 257) <= 1)
    }
  }

  @Test func croppedNegativesKeepTheStripOrientation() throws {
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 4, height: 3))
    let scan = Strip(
      image: Raster(width: 4, height: 3, pixels: (0..<36).map { UInt16($0 * 1500) }),
      frames: [frame])
    let turned = Adjust(turns: 1, mirrored: true)
    func sheet(_ edit: Adjust, negative: Bool) throws -> ContactSheet.Tile {
      let page = try ContactSheet(
        strip: scan, frames: [frame], edits: [edit], indices: [0],
        negative: negative, style: .filmstrip)
      return try #require(page.tiles.first)
    }
    let raw = try sheet(Adjust(), negative: true)
    let edited = try sheet(turned, negative: true)
    let positive = try sheet(turned, negative: false)
    #expect(edited.dimensions == CGSize(width: 4, height: 3))
    #expect(positive.dimensions == edited.dimensions)
    let a = try #require(raw.image.dataProvider?.data)
    let b = try #require(edited.image.dataProvider?.data)
    #expect((a as Data) == (b as Data))
  }

  private func perforatedStrip() -> Strip {
    let width = 128
    let height = 60
    var pixels = [UInt16]()
    for y in 0..<height {
      for x in 0..<width {
        let hole = (y < 8 || y >= 52) && x % 8 < 4
        let value: UInt16 = hole ? .max : UInt16(9000 + x * 180 + y * 130)
        pixels += [value, value, value]
      }
    }
    let frames = [2, 66].map { Frame(rect: CGRect(x: $0, y: 10, width: 60, height: 40)) }
    return Strip(image: Raster(width: width, height: height, pixels: pixels), frames: frames)
  }

  @Test(arguments: [false, true])
  func positiveEdgesUseTheWholeExposureAndSurviveAssembly(full: Bool) throws {
    let strip = perforatedStrip()
    let crops = strip.frames.map { Frame(rect: $0.rect.insetBy(dx: 4, dy: 6)) }
    let edits = crops.map { _ in Adjust(exposure: 0.4, turns: 1) }
    let print = try ContactSheet(
      strip: strip, frames: crops, edits: edits, indices: [1], negative: false, style: .filmstrip,
      scannedEdges: true, reverseStrip: true, fullRoll: full, rotate180: true)
    let tile = try #require(print.tiles.first)
    let expected = try ColorEngine.render(
      strip, frame: Frame(rect: CGRect(x: 64, y: 0, width: 64, height: 60)),
      adjust: Adjust(exposure: 0.4, turns: 2, mirrored: true, fullBorder: true), maxSide: 0)
    let pixels = try #require(tile.image.dataProvider?.data)
    #expect(tile.dimensions == CGSize(width: 64, height: 60))
    for y in [5, 54] {
      #expect(expected.pixels[3 * (y * 64 + 1)] > 50000)
    }
    let small = try ColorEngine.render(
      strip, frame: crops[1], adjust: Adjust(exposure: -1, fullBorder: true),
      maxSide: 32, averageArea: true)
    try #require(small.width == 32 && small.height == 30)
    for y in [2, 27] {
      #expect(small.pixels[3 * (y * 32 + 1)] > 50000)
    }
    #expect(pixels as Data == expected.pixels.withUnsafeBytes { Data($0) })
    if full {
      let roll = try ProofRoll().adding(print, label: FilmLabel(first: 4), name: "Strip")
      let result = try roll.sheet()
      #expect(result.scannedEdges && !result.negative)
      #expect(result.tiles.first?.image === tile.image)
      #expect(result.tiles.first?.number == 4)
      #expect(try result.render(title: "", label: roll.label).width == 3600)
    } else {
      #expect(try print.render(title: "").width == 3600)
    }
  }

  @Test func positiveEdgesRequireFilmAndStaySeparateFromIndividualExports() throws {
    let strip = perforatedStrip()
    let crops = strip.frames.map { Frame(rect: $0.rect.insetBy(dx: 4, dy: 6)) }
    let edits = [Adjust(fullBorder: true), Adjust(negative: false)]
    let print = try ContactSheet(
      strip: strip, frames: crops, edits: edits, indices: [0], negative: false, style: .filmstrip)
    let tile = try #require(print.tiles.first)
    #expect(tile.image.width == 52 && tile.image.height == 28)
    #expect(throws: CocoaError.self) {
      try ContactSheet(
        strip: strip, frames: crops, edits: edits, indices: [0, 1], negative: false,
        style: .filmstrip, scannedEdges: true)
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"] != nil))
  func singleScanKeepsBothRealEdgesAndTheTransportDirection() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"])
    let strip = StripDetector.detect(try RasterIO.read(URL(fileURLWithPath: path)))
    let border = try #require(strip.singleBorder)
    let horizontal = try #require(strip.singleHorizontal as Bool?)
    let expected =
      horizontal ? border.size : CGSize(width: border.height, height: border.width)
    func tile(negative: Bool, rotate180: Bool = false) throws -> ContactSheet.Tile {
      let print = try ContactSheet(
        strip: strip, frames: strip.frames, edits: [Adjust(turns: 2, mirrored: true)], indices: [0],
        negative: negative, style: .filmstrip, scannedEdges: true, fullRoll: true,
        rotate180: rotate180)
      let tile = try #require(print.tiles.first)
      #expect(tile.dimensions == expected)
      return tile
    }
    let raw = try tile(negative: true)
    let positive = try tile(negative: false)
    let rotated = try tile(negative: false, rotate180: true)
    #expect(raw.image.width == positive.image.width && raw.image.height == positive.image.height)
    let normal = try #require(positive.image.dataProvider?.data) as Data
    let turned = try #require(rotated.image.dataProvider?.data) as Data
    try #require(normal.count == turned.count && normal != turned)
    let pixelBytes = positive.image.bitsPerPixel / 8
    let strideBytes = max(1, normal.count / pixelBytes / 100) * pixelBytes
    for i in stride(from: 0, to: normal.count, by: strideBytes) {
      let j = normal.count - i - pixelBytes
      #expect(normal[i..<(i + pixelBytes)] == turned[j..<(j + pixelBytes)])
    }
  }

  @Test func printedEdgeCodesLeaveSomeOfTheFilmBaseVisible() throws {
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 6, height: 4))
    let scan = Strip(
      image: Raster(width: 6, height: 4, pixels: Array(repeating: 30000, count: 72)),
      frames: [frame])
    let base = FilmBase(red: 39064, green: 24000, blue: 18000)
    let sheet = try ContactSheet(
      strip: scan, frames: [frame], edits: [Adjust(filmBase: base)], indices: [0],
      negative: true, style: .filmstrip)
    let image = try sheet.render(title: "Test", label: FilmLabel(stock: "TEST 100", first: 4))
    let data = try #require(image.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(data))
    let rail = try #require(sheet.layout.strips.first)
    let darkest = (Int(rail.minY)..<Int(rail.minY + sheet.layout.pitch * 0.39)).map { y in
      let row = y * image.bytesPerRow
      return stride(from: row + Int(rail.minX) * 4, to: row + Int(rail.midX) * 4, by: 4)
        .reduce(255) { min($0, Int(pixels[$1])) }
    }.min()
    let red = try #require(darkest)
    #expect((63...120).contains(red))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil))
  func scannedEdgesUseOnlySelectedExposuresWithTheirOriginalMarkings() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_ROLL"])
    let input = URL(fileURLWithPath: path).appendingPathComponent("GT-X900-2400.tif")
    let scan = StripDetector.detect(try RasterIO.read(input))
    let frames = Array(scan.frames.reversed())
    try #require(frames.count == 5)
    let edits = frames.map { _ in Adjust(turns: 3, mirrored: true) }
    let selected = [0, 2, 4]
    let film = try #require(
      ScannedFilm(strip: scan, frames: frames, edits: edits, indices: selected))
    #expect(film.exposures.count == 3)
    var flipped = edits
    flipped[0].mirrored = false
    let mixed = try #require(
      ScannedFilm(strip: scan, frames: frames, edits: flipped, indices: selected))
    #expect(mixed.orientation == film.orientation)
    #expect(film.orientation == Adjust(turns: 3, mirrored: true, negative: false))
    for (tile, index) in zip(film.exposures, selected) {
      #expect(tile.rect.contains(frames[index].rect))
      #expect(tile.rect.width > frames[index].rect.width * 1.4)
      #expect(!tile.rect.intersects(frames[1].rect) && !tile.rect.intersects(frames[3].rect))
    }
    let sheet = try ContactSheet(
      strip: scan, frames: frames, edits: edits, indices: selected,
      negative: true, style: .filmstrip, scannedEdges: true)
    #expect(sheet.tiles.map(\.number) == [1, 3, 5])
    let reversed = try ContactSheet(
      strip: scan, frames: scan.frames, edits: flipped, indices: selected,
      negative: true, style: .filmstrip, scannedEdges: true, reverseStrip: true)
    #expect(reversed.tiles.map(\.number) == [5, 3, 1])
    for (a, b) in zip(sheet.tiles, reversed.tiles) {
      let first = try #require(a.image.dataProvider?.data)
      let second = try #require(b.image.dataProvider?.data)
      #expect((first as Data) == (second as Data))
    }
    let roll = try ContactSheet(
      strip: scan, frames: frames, edits: flipped, indices: selected,
      negative: true, style: .filmstrip, scannedEdges: true, fullRoll: true)
    try verifyRollGeometry(roll)
    let page = try sheet.render(title: "Scanned edges")
    #expect(page.width == 3600 && page.height <= 4800)
    #expect(!ScannedFilm.available(strip: scan, frames: frames, edits: edits, indices: [6]))
    #expect(!ScannedFilm.available(strip: scan, frames: frames, edits: edits, indices: []))
    #expect(!ScannedFilm.available(strip: scan, frames: frames, edits: edits, indices: [0, 0]))
    #expect(
      !ScannedFilm.available(
        strip: scan, frames: frames, edits: frames.map { _ in Adjust(negative: false) },
        indices: selected))
  }

  private func verifyRollGeometry(_ roll: ContactSheet) throws {
    #expect(roll.base != nil)
    for tile in roll.tiles {
      let box = roll.rollBox(tile, at: tile.number + 2)
      let ratio = tile.dimensions.width / tile.dimensions.height
      #expect(abs(box.width / box.height - ratio) < 0.00001)
    }
    #expect(try roll.render(title: "Roll", label: FilmLabel(first: 4)).width == 3600)
  }
}
