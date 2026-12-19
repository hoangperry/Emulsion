import Foundation
import Testing

@testable import Emulsion

struct RecipeTests {
  private let raster = Raster(width: 2, height: 1, pixels: [0, 1, 2, 65535, 32768, 65535])
  private let frame = Frame(rect: CGRect(x: 0, y: 0, width: 2, height: 1))

  @Test func rollNumberingStartsAtTheFirstFrame() {
    let label = FilmLabel()
    #expect(label.stock.isEmpty)
    #expect(label.number(at: 0) == 1)
    #expect(label.number(at: 3) == 4)
    #expect(FilmLabel(first: 99).number(at: 1) == 100)
    let reverse = FilmLabel(first: 2, descending: true)
    #expect((0...3).map { reverse.number(at: $0) } == [2, 1, 0, -1])
  }

  @Test func rejectsInvalidLabelsOnReadAndWrite() throws {
    for label in [
      FilmLabel(first: -1), FilmLabel(first: 100),
      FilmLabel(stock: String(repeating: "a", count: 41)),
      FilmLabel(stock: "A\r\nB"), FilmLabel(stock: "A\u{2028}B"), FilmLabel(stock: "A\0B"),
    ] {
      #expect(throws: (any Error).self) {
        try Recipe.encode(raster, [frame], [Adjust()], [true], filmLabel: label)
      }
      let invalid = Recipe(
        version: 1, width: 2, height: 1, areas: [frame.rect], partial: [false],
        edits: [Adjust()], included: [true], filmLabel: label)
      let data = try JSONEncoder().encode(invalid)
      #expect(throws: (any Error).self) { try Recipe.decode(data, for: raster) }
    }
  }

  @Test @MainActor func installsAndRestoresRollLabels() async throws {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let scan = base.appendingPathExtension("jpg")
    let file = base.appendingPathExtension("json")
    defer {
      try? FileManager.default.removeItem(at: scan)
      try? FileManager.default.removeItem(at: file)
    }
    try RasterIO.write(raster, to: scan)
    let studio = Studio()
    studio.filmLabel = FilmLabel(stock: "Previous roll")
    try await studio.install(scan)
    #expect(studio.filmLabel == FilmLabel())
    for first in [0, 99] {
      let label = FilmLabel(
        stock: String(repeating: "ế", count: 40), first: first, descending: true)
      let data = try Recipe.encode(raster, [frame], [Adjust()], [true], filmLabel: label)
      try data.write(to: file)
      try await studio.applyRecipe(file)
      #expect(studio.filmLabel == label)
    }
    let legacy = try Recipe.encode(raster, [frame], [Adjust()], [true])
    #expect(legacy.range(of: Data("filmLabel".utf8)) == nil)
    try legacy.write(to: file)
    try await studio.applyRecipe(file)
    #expect(studio.filmLabel == FilmLabel())
  }
}
