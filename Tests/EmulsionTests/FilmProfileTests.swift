import Foundation
import SwiftUI
import Testing

@testable import Emulsion

struct FilmProfileTests {
  let base = FilmBase(red: 45000, green: 31000, blue: 18000)
  let otherBase = FilmBase(red: 37000, green: 29200, blue: 15500)
  let raster = Raster(width: 3, height: 2, pixels: (0..<18).map { UInt16(2000 + 3000 * $0) })

  @Test(arguments: [true, false])
  func portableRoundTripKeepsAllProcessingAndNoLocalSettings(negative: Bool) throws {
    let source = Adjust(
      exposure: 0.15, contrast: 1.15, saturation: 0.93, cyan: 0.05, magenta: -0.012, yellow: 0.02,
      zone: 2, gamma: 1.3, turns: 1, mirrored: true, negative: negative, dust: true,
      monochrome: true, blackPoint: 38, whitePoint: 64500, midtone: 0.9, sharpness: 0.7,
      radius: 3, filmBase: base)
    let original = try FilmProfile(name: "  Ánh chiều  ", adjust: source)
    let bytes = try original.encode()
    let text = try #require(String(data: bytes, encoding: .utf8))
    for key in ["filmBase", "turns", "mirrored", "areas", "width", "path", "included"] {
      #expect(!text.contains(key))
    }
    let restored = try FilmProfile.decode(bytes)
    #expect(restored == original)
    #expect(restored.name == "Ánh chiều")
    let destination = Adjust(turns: -1, negative: !negative, filmBase: otherBase)
    var expected = source
    expected.turns = -1
    expected.mirrored = false
    expected.filmBase = otherBase
    #expect(restored.applying(to: destination) == expected)
    #expect(restored.applying(to: Adjust()).filmBase == nil)
  }

  @Test func rejectsMissingFieldsUnknownVersionAndInvalidValues() throws {
    for name in ["", "  ", "print\nname", String(repeating: "a", count: 81)] {
      #expect(throws: (any Error).self) { try FilmProfile(name: name, adjust: Adjust()) }
    }
    for bad in [Adjust(exposure: .infinity), Adjust(blackPoint: 120, whitePoint: 119)] {
      #expect(throws: (any Error).self) { try FilmProfile(name: "Test", adjust: bad) }
    }
    let bytes = try FilmProfile(name: "Print", adjust: Adjust()).encode()
    var document = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
    document["version"] = 2
    let future = try JSONSerialization.data(withJSONObject: document)
    document["version"] = 1
    var settings = try #require(document["settings"] as? [String: Any])
    settings["zone"] = -1
    document["settings"] = settings
    let invalid = try JSONSerialization.data(withJSONObject: document)
    settings.removeValue(forKey: "negative")
    settings["zone"] = 0
    document["settings"] = settings
    let missing = try JSONSerialization.data(withJSONObject: document)
    for data in [Data(), Data("{}".utf8), future, missing, invalid] {
      #expect(throws: (any Error).self) { try FilmProfile.decode(data) }
    }
  }

  @Test func acceptsOnlyBoundedLocalJSONFiles() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let profile = try FilmProfile(name: "Slide", adjust: Adjust(negative: false))
    let bytes = try profile.encode()
    let file = folder.appendingPathComponent("Print.JSON")
    try await profile.write(to: file)
    #expect(try await FilmProfile.load(file) == profile)
    let recipe = folder.appendingPathComponent("Roll.json")
    let sentinel = Data("existing recipe".utf8)
    try sentinel.write(to: recipe)
    await #expect(throws: (any Error).self) { try await profile.write(to: recipe) }
    #expect(try Data(contentsOf: recipe) == sentinel)
    let wrongType = folder.appendingPathComponent("Print.tif")
    await #expect(throws: (any Error).self) { try await profile.write(to: wrongType) }
    try bytes.write(to: wrongType)
    #expect(throws: (any Error).self) { try FilmProfile.read(wrongType) }
    let bad = folder.appendingPathComponent("folder.json")
    try FileManager.default.createDirectory(at: bad, withIntermediateDirectories: false)
    #expect(throws: (any Error).self) { try FilmProfile.read(bad) }
    let padded = bytes + Data(repeating: 0x20, count: 65536)
    try padded.write(to: file)
    #expect(throws: (any Error).self) { try FilmProfile.decode(padded) }
    #expect(throws: (any Error).self) { try FilmProfile.read(file) }
  }

  @MainActor private func makeStudio() -> Studio {
    let studio = Studio()
    studio.frames = [
      Frame(rect: CGRect(x: 0, y: 0, width: 2, height: 1)),
      Frame(rect: CGRect(x: 0, y: 1, width: 3, height: 1), partial: true),
      Frame(rect: CGRect(x: 2, y: 0, width: 1, height: 2)),
    ]
    studio.strip = Strip(image: raster, frames: studio.frames)
    studio.edits = [
      Adjust(turns: 1, filmBase: base), Adjust(mirrored: true), Adjust(filmBase: otherBase),
    ]
    studio.included = [true, false, true]
    studio.index = 1
    studio.thumbs = [nil, nil, nil]
    return studio
  }

  @Test(arguments: [true, false])
  @MainActor func previewsAndAppliesExactlyTheIntendedFrames(selected: Bool) async throws {
    let studio = makeStudio()
    let selection = FilmProfileTarget(studio, selected: selected)
    let profile = try FilmProfile(name: "Slide", adjust: Adjust(contrast: 0.9, negative: false))
    let old = studio.edits
    let crops = studio.frames.map(\.rect)
    let indices = selected ? [0, 2] : [1]
    #expect(selection.indices == indices)
    #expect(selection.previewIndex == indices.first)
    let previews = try await studio.previewProfile(profile, for: selection)
    #expect(previews.count == 2)
    #expect(studio.edits == old)
    #expect(studio.thumbs.allSatisfy { $0 == nil })
    studio.mode = 4
    studio.prior = studio.adjust
    try await studio.applyProfile(profile, to: selection)
    for i in old.indices {
      let expected = indices.contains(i) ? profile.applying(to: old[i]) : old[i]
      #expect(studio.edits[i] == expected)
      #expect((studio.thumbs[i] != nil) == indices.contains(i))
    }
    #expect(studio.included == [true, false, true])
    #expect(studio.frames.map(\.rect) == crops)
    #expect(studio.mode == 0 && studio.prior == nil)
  }

  @Test @MainActor func refusesStaleOrEmptySelectionAndCancelsWithoutPartialChanges() async throws {
    let studio = makeStudio()
    let profile = try FilmProfile(name: "Warm", adjust: Adjust(yellow: 0.1))
    let stale = FilmProfileTarget(studio, selected: true)
    studio.edits[2].exposure = 0.5
    let revised = studio.edits
    await #expect(throws: (any Error).self) { try await studio.applyProfile(profile, to: stale) }
    let changed = FilmProfileTarget(studio, selected: true)
    studio.included = [false, false, false]
    await #expect(throws: (any Error).self) { try await studio.applyProfile(profile, to: changed) }
    let empty = FilmProfileTarget(studio, selected: true)
    #expect(empty.previewIndex == nil)
    await #expect(throws: (any Error).self) { try await studio.applyProfile(profile, to: empty) }
    let current = FilmProfileTarget(studio, selected: false)
    let task = Task { try await studio.applyProfile(profile, to: current) }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(studio.edits == revised)
    #expect(studio.thumbs.allSatisfy { $0 == nil })
  }

  @Test @MainActor func sheetFitsTheMinimumWorkspace() throws {
    _ = NSApplication.shared
    let host = NSHostingView(rootView: FilmProfilePanel(studio: makeStudio()))
    let size = host.fittingSize
    #expect(size.width > 0 && size.width <= 950)
    #expect(size.height > 0 && size.height <= 620)
  }

  @Test func loadedAndBuiltInLooksRespectTheChosenInput() throws {
    let input = Adjust(contrast: 1.15, negative: true)
    var draft = FilmProfileDraft(current: input)
    #expect(draft.edit == input)
    let slide = try FilmProfile(name: "Velvet", adjust: Adjust(saturation: 0.8, negative: false))
    draft.use(slide)
    #expect(draft.name == "Velvet")
    #expect(draft.edit == slide.applying(to: input))
    draft.select(.warm)
    #expect(!draft.edit.negative && draft.edit.yellow > 0)
    draft.select(.vivid)
    #expect(!draft.edit.negative && draft.edit.saturation > 1)
    draft.select(.monochrome)
    #expect(!draft.edit.negative && draft.edit.monochrome)
    draft.negative = true
    draft.select(.neutral)
    #expect(draft.edit == Adjust())
    draft.select(.imported)
    #expect(draft.edit == slide.applying(to: input))
    draft.select(.current)
    #expect(draft.edit == input)
  }

  @Test @MainActor func displayedProofHasBothFrames() async throws {
    _ = NSApplication.shared
    let studio = makeStudio()
    let selection = FilmProfileTarget(studio, selected: false)
    let profile = try FilmProfile(name: "Slide", adjust: Adjust(negative: false))
    let images = try await studio.previewProfile(profile, for: selection)
    try #require(images.count == 2)
    let pair = FilmProfileComparison(index: studio.index, before: images[0], after: images[1])
    let host = NSHostingView(rootView: pair.frame(width: 760, height: 258))
    host.frame = CGRect(origin: .zero, size: host.fittingSize)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let y = bitmap.pixelsHigh / 2
    let left = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 4, y: y))
    let right = try #require(bitmap.colorAt(x: bitmap.pixelsWide * 3 / 4, y: y))
    #expect(left.alphaComponent > 0 && right.alphaComponent > 0)
    #expect(left != right)
  }

  @Test @MainActor func applyingCurrentLookRetainsAnExistingLabMatch() async throws {
    let studio = makeStudio()
    studio.mode = 4
    studio.prior = Adjust()
    let selection = FilmProfileTarget(studio, selected: false)
    let profile = try FilmProfile(name: "Current", adjust: studio.adjust)
    try await studio.applyProfile(profile, to: selection)
    #expect(studio.prior != nil && studio.mode == 4)
  }
}
