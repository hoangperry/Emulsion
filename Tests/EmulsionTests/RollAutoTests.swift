import Foundation
import Testing

@testable import Emulsion

struct RollAutoTests {
  private let roll = UUID()

  private func negative(_ cast: Double, border: UInt16 = 24000, flat: Bool = false) -> Strip {
    let width = 100
    let height = 80
    var pixels = [UInt16](repeating: border, count: width * height * 3)
    for row in 16..<64 {
      for col in 20..<80 {
        let d = flat ? 1 : 0.4 + Double(col - 20) / 36 + Double(row - 16) / 160
        let offset = (row * width + col) * 3
        pixels[offset] = UInt16(58000 * exp(-d - cast))
        pixels[offset + 1] = UInt16(36000 * exp(-d))
        pixels[offset + 2] = UInt16(20000 * exp(-d + cast))
      }
    }
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: width, height: height))
    return Strip(image: Raster(width: width, height: height, pixels: pixels), frames: [frame])
  }

  private func model(_ casts: [Double]) throws -> RollBalance {
    let samples = try casts.map { cast in
      let strip = negative(cast)
      return try RollSample.measure(
        strip, frames: strip.frames, edits: [Adjust()], included: [true])
    }
    return try RollBalance.fit(
      samples, roll: roll, capture: .scanner, format: .standard,
      label: FilmLabel(stock: "Gold"))
  }

  @Test func balanceLearnsBothStripsAndKeepsSceneColors() throws {
    let profile = try model([0.18, -0.18])
    #expect(profile.isValid)
    for cast in [0.18, -0.18] {
      let strip = negative(cast)
      let edit = Adjust(autoColor: true, rollBalance: profile)
      let output = try ColorEngine.render(strip, frame: strip.frames[0], adjust: edit, maxSide: 0)
      let center = (40 * 100 + 50) * 3
      let changed = negative(cast, border: 65535)
      let clean = try ColorEngine.render(
        changed, frame: changed.frames[0], adjust: edit, maxSide: 0)
      #expect(output.pixels[center...center + 2] == clean.pixels[center...center + 2])
      let difference = Double(output.pixels[center]) - Double(output.pixels[center + 2])
      #expect(cast * difference > 1000)
      var brighter = edit
      brighter.exposure = 0.6
      let next = try ColorEngine.render(strip, frame: strip.frames[0], adjust: brighter, maxSide: 0)
      #expect(next.pixels[center + 1] > output.pixels[center + 1])
    }
  }

  @Test func importedRollBalanceRejectsDifferentStockSourceAndFormat() throws {
    let edit = Adjust(autoColor: true, rollBalance: try model([0.15, -0.15]))
    let url = URL(fileURLWithPath: "/tmp/saved.tif")
    try RollBalance.validate(
      [edit], source: url, cameraNegative: false, format: .standard,
      label: FilmLabel(stock: " GOLD "))
    for (stock, camera, format) in [
      ("Gold", true, FilmFormat.standard), ("Other", false, .standard), ("Gold", false, .sixSix),
    ] {
      #expect(throws: Scanner.Failure.self) {
        try RollBalance.validate(
          [edit], source: url, cameraNegative: camera, format: format,
          label: FilmLabel(stock: stock))
      }
    }
  }

  @Test func samplingIgnoresBordersPartialFramesAndManualEdits() throws {
    let plain = negative(0.1)
    let changed = negative(0.1, border: 65535)
    let base = try RollSample.measure(
      plain, frames: plain.frames, edits: [Adjust()], included: [true])
    let edited = Adjust(exposure: 1, cyan: 0.5, turns: 1, mirrored: true, fullBorder: true)
    let partial = Frame(rect: plain.frames[0].rect, partial: true)
    let other = try RollSample.measure(
      changed, frames: changed.frames + [partial], edits: [edited, edited], included: [true, true])
    #expect(base == other)
    let blank = negative(0, flat: true)
    #expect(
      try RollSample.measure(blank, frames: blank.frames, edits: [edited], included: [true]) == nil)
    #expect(
      try RollSample.measure(
        plain, frames: plain.frames, edits: [Adjust(monochrome: true)], included: [true]) == nil)
    #expect(
      try RollSample.measure(
        plain, frames: plain.frames, edits: [Adjust(negative: false)], included: [true]) == nil)
    #expect(throws: CocoaError.self) {
      try RollSample.measure(plain, frames: plain.frames, edits: [Adjust()], included: [])
    }
    let crop = Frame(rect: CGRect(x: 25, y: 22, width: 26, height: 30))
    let selected = try RollSample.measure(
      plain, frames: [crop] + plain.frames, edits: [edited, edited], included: [false, true])
    #expect(base == selected)
    #expect(throws: Scanner.Failure.self) { try model([0.1]) }
  }

  @Test func outlierStripCannotDominateAndProfilesStayPortable() throws {
    let shared = try model([0.0, 0.0, -0.3])
    let neutral = try model([0.0, 0.0, 0.0])
    #expect(shared == neutral)
    let strip = negative(0)
    let edit = Adjust(exposure: 0.6, magenta: 0.04, autoColor: true, rollBalance: shared)
    let data = try Recipe.encode(strip.image, strip.frames, [edit], [true])
    let restored = try Recipe.decode(data, for: strip.image)
    #expect(restored.edits == [edit])
    let preset = try FilmProfile(name: "Test", adjust: edit)
    #expect(preset.applying(to: Adjust()).rollBalance == nil)
    #expect(edit.balanced.rollBalance == nil)
    var invalid = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var edits = try #require(invalid["edits"] as? [[String: Any]])
    var entry = try #require(edits[0]["rollBalance"] as? [String: Any])
    entry["levels"] = [[0.0]]
    edits[0]["rollBalance"] = entry
    invalid["edits"] = edits
    let corrupt = try JSONSerialization.data(withJSONObject: invalid)
    #expect(throws: (any Error).self) { try Recipe.decode(corrupt, for: strip.image) }
  }

  @Test @MainActor func onlyCheckedFramesOnCurrentAndSavedStripsTeachRollAuto() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LibraryStore(folder: folder)
    let studio = Studio()
    var roll = LibraryRoll(name: "Trip", stock: "Gold")
    for (index, cast) in [-0.30, 0.04, 0.05].enumerated() {
      let url = folder.appending(path: "\(index).tif")
      try RasterIO.write(negative(cast).image, to: url)
      try await studio.install(url, allowEdgeReading: false)
      studio.included = [index != 0]
      roll.save(try await LibraryStrip(studio))
    }
    try store.write([roll], replacing: [])
    try await studio.applyRollAuto(store: store)
    let shared = try #require(studio.adjust.rollBalance)
    #expect(shared.strips == 2)
    #expect(shared.frames == 2)
    studio.undoAuto()
    studio.included = [false]
    await #expect(throws: Scanner.Failure.self) { try await studio.applyRollAuto(store: store) }
    #expect(studio.adjust.rollBalance == nil)
  }

  @Test @MainActor func rollLockPersistsAndUndoKeepsOtherEdits() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = LibraryStore(folder: folder)
    let studio = Studio()
    var roll = LibraryRoll(name: "Trip", stock: "Gold")
    for (index, cast) in [0.12, -0.15].enumerated() {
      let url = folder.appending(path: "\(index).tif")
      try RasterIO.write(negative(cast).image, to: url)
      try await studio.install(url, allowEdgeReading: false)
      studio.filmLabel.stock = "GOLD"
      roll.save(try await LibraryStrip(studio))
    }
    try store.write([roll], replacing: [])
    studio.adjust.exposure = 0.8
    studio.adjust.magenta = -0.12
    studio.adjust.turns = 2
    let original = studio.edits
    try await studio.applyRollAuto(store: store)
    let shared = try #require(studio.adjust.rollBalance)
    #expect(shared.strips == 2)
    #expect(studio.adjust.exposure == 0.8 && studio.adjust.magenta == -0.12)
    #expect(studio.adjust.turns == 2 && studio.canUndoAuto)
    try await studio.useStripAuto()
    #expect(studio.edits == original)
    studio.undoAuto()
    #expect(studio.adjust.rollBalance == shared)
    try await studio.setRollLock(shared, store: store)
    #expect(try store.read().first?.lockedBalance == shared)
    try await studio.useStripAuto()
    #expect(studio.edits == original)
    let second = Studio()
    try await roll.strips[0].reopen(in: second)
    try FileManager.default.removeItem(at: roll.strips[1].source)
    try await second.applyRollAuto(store: store)
    #expect(second.adjust.rollBalance == shared)
    try await second.setRollLock(nil, store: store)
    #expect(try store.read().first?.lockedBalance == nil)
    let before = second.snapshot
    await #expect(throws: (any Error).self) { try await second.applyRollAuto(store: store) }
    #expect(second.snapshot == before)
    second.filmLabel.stock = "Portra"
    await #expect(throws: Scanner.Failure.self) { try await second.applyRollAuto(store: store) }
  }
}
