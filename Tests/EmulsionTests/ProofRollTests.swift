import Foundation
import Testing

@testable import Emulsion

struct ProofRollTests {
  private func proof(_ indices: [Int], negative: Bool = false, full: Bool = true) throws
    -> ContactSheet
  {
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 6, height: 4))
    let raster = Raster(width: 6, height: 4, pixels: Array(repeating: 32000, count: 72))
    let frames = Array(repeating: frame, count: 40)
    return try ContactSheet(
      strip: Strip(image: raster, frames: [frame]), frames: frames,
      edits: frames.map { _ in Adjust(negative: false) }, indices: indices, negative: negative,
      style: .filmstrip, fullRoll: full)
  }

  @Test func disjointStripsRetainTheirPositionsAndSupportRemoval() throws {
    let odd = try proof([0, 2])
    let first = try ProofRoll().adding(odd, label: FilmLabel(stock: "Gold", first: 4), name: "A")
    let second = try first.adding(odd, label: FilmLabel(first: 7, descending: true), name: "B")
    #expect(first.count == 2)
    #expect(second.entries.map(\.numbers) == [[4, 6], [7, 5]])
    #expect(second.label == FilmLabel(stock: "Gold"))
    #expect(try second.sheet().tiles.map(\.number).sorted() == [4, 5, 6, 7])
    let removed = second.removing(try #require(second.entries.first?.id))
    #expect(removed.count == 2 && removed.revision != second.revision)
    #expect(removed.label == second.label)
    let empty = removed.removing(try #require(removed.entries.first?.id))
    #expect(empty.count == 0 && empty.label == FilmLabel())
    #expect(throws: (any Error).self) { try empty.sheet() }
  }

  @Test func incompatibleOrOverlappingStripsFailWithoutChangingRoll() throws {
    let sheet = try proof([0, 2])
    let label = FilmLabel(stock: "PX", first: 40, descending: true)
    let first = try ProofRoll().adding(sheet, label: label, name: "A")
    #expect(first.label == label)
    #expect(try first.sheet().tiles.map(\.number) == [1, 3])
    #expect(throws: ProofRoll.Problem.overlap(38)) {
      try first.adding(sheet, label: FilmLabel(first: 36), name: "B")
    }
    #expect(throws: ProofRoll.Problem.stock) {
      try first.adding(sheet, label: FilmLabel(stock: "Other"), name: "B")
    }
    #expect(throws: ProofRoll.Problem.appearance) {
      try first.adding(proof([0], negative: true), label: FilmLabel(), name: "B")
    }
    #expect(throws: ContactSheet.RollNumberError.self) {
      try first.adding(sheet, label: FilmLabel(first: 39), name: "B")
    }
    #expect(throws: (any Error).self) {
      try first.adding(proof([0], full: false), label: FilmLabel(), name: "B")
    }
    #expect(first.count == 2)
  }

  @Test func allFortyPositionsCanBeFilled() throws {
    let roll = try stride(from: 1, through: 40, by: 5).reduce(ProofRoll()) { roll, start in
      try roll.adding(proof(Array(0..<5)), label: FilmLabel(first: start), name: "Strip \(start)")
    }
    #expect(roll.count == 40)
    let result = try roll.sheet()
    #expect(result.tiles.map(\.number) == Array(1...40))
    #expect(try result.render(title: "One roll", label: roll.label).width == 3600)
  }

  @Test func preservesKnownFilmCodesAndRejectsConflictingCodes() throws {
    let proof = try proof([0])
    let first = try ProofRoll().adding(proof, label: FilmLabel(), name: "A")
    let second = try first.adding(
      proof, label: FilmLabel(first: 2, dxCode: "96-1"), name: "B")
    let third = try second.adding(proof, label: FilmLabel(first: 3), name: "C")
    #expect(third.label.dxCode == "96-1")
    let fourth = try third.adding(
      proof, label: FilmLabel(first: 4, dxCode: "096-01"), name: "D")
    #expect(fourth.label.dxCode == "96-1")
    #expect(throws: ProofRoll.Problem.stock) {
      try fourth.adding(proof, label: FilmLabel(first: 5, dxCode: "96-15"), name: "E")
    }
  }

  @Test(
    .enabled(
      if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil
        && ProcessInfo.processInfo.environment["EMULSION_EDGE_FIXTURE"] != nil))
  @MainActor func rollContainsProofsFromTwoDifferentScannerFiles() async throws {
    let env = ProcessInfo.processInfo.environment
    let first = URL(fileURLWithPath: try #require(env["EMULSION_ROLL"]))
      .appendingPathComponent("GT-X900-2400.tif")
    let second = URL(fileURLWithPath: try #require(env["EMULSION_EDGE_FIXTURE"]))
    let studio = Studio()
    func add(_ file: URL, first: Int) async throws -> ContactSheet.Tile {
      try await studio.install(file)
      let strip = try #require(studio.strip)
      let sheet = try ContactSheet(
        strip: strip, frames: studio.frames, edits: studio.edits, indices: [0], negative: false,
        style: .filmstrip, fullRoll: true)
      studio.proofRoll = try studio.proofRoll.adding(
        sheet, label: FilmLabel(first: first), name: file.lastPathComponent)
      return try #require(sheet.tiles.first)
    }
    let a = try await add(first, first: 4)
    studio.useFilmNumbers = true
    let b = try await add(second, first: 9)
    #expect(!studio.useFilmNumbers)
    let roll = try studio.proofRoll.sheet()
    #expect(roll.tiles.map(\.number) == [4, 9])
    #expect(roll.tiles.first?.image === a.image)
    #expect(roll.tiles.last?.image === b.image)
    #expect(a.dimensions != b.dimensions)
    #expect(try roll.render(title: "V700", label: studio.proofRoll.label).width == 3600)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil))
  @MainActor func v700ProofSurvivesOpeningAnotherFileAndMatchesOnePass() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_ROLL"])
    let file = URL(fileURLWithPath: path).appendingPathComponent("GT-X900-2400.tif")
    let studio = Studio()
    try await studio.install(file)
    let scan = try #require(studio.strip)
    let frames = Array(scan.frames.reversed())
    let label = FilmLabel(stock: "Kodak Pro 100", first: 4)
    func proof(_ indices: [Int]) throws -> ContactSheet {
      try ContactSheet(
        strip: scan, frames: frames, edits: frames.map { _ in Adjust() }, indices: indices,
        negative: true, style: .filmstrip, scannedEdges: true, fullRoll: true)
    }
    studio.proofRoll = try ProofRoll().adding(proof([0, 1, 2]), label: label, name: "A")
    let other = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".tif")
    defer { try? FileManager.default.removeItem(at: other) }
    try RasterIO.write(
      Raster(width: 64, height: 64, pixels: Array(repeating: 30000, count: 12288)), to: other)
    try await studio.install(other)
    let roll = try studio.proofRoll.adding(proof([3, 4]), label: label, name: "B")
    #expect(roll.count == 5)
    let combined = try roll.sheet().render(title: "V700", label: roll.label)
    let single = try proof(Array(0...4)).render(title: "V700", label: label)
    let left = try #require(combined.dataProvider?.data)
    let right = try #require(single.dataProvider?.data)
    #expect((left as Data) == (right as Data))
  }
}
