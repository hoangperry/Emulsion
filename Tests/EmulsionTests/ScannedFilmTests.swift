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
    #expect(positive.dimensions == CGSize(width: 3, height: 4))
    let a = try #require(raw.image.dataProvider?.data)
    let b = try #require(edited.image.dataProvider?.data)
    #expect((a as Data) == (b as Data))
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
