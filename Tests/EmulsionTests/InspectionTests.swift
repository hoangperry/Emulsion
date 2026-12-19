import SwiftUI
import Testing

@testable import Emulsion

struct InspectionTests {
  @MainActor private func sample() -> Studio {
    let image = Raster(
      width: 2000, height: 12, pixels: (0..<72000).map { UInt16($0 % 65536) },
      dpi: ScanResolution(x: 2400, y: 3200))
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 2000, height: 12))
    let studio = Studio()
    studio.strip = Strip(image: image, frames: [frame])
    studio.frames = [frame]
    studio.edits = [Adjust(turns: 1, negative: false)]
    studio.thumbs = [nil]
    studio.included = [true]
    return studio
  }

  @Test @MainActor func nativeProofUsesOrientedOriginalAndInvalidatesOnEdit() async throws {
    let studio = sample()
    await studio.refresh()
    #expect(studio.proofs.first?.height == 1800)
    studio.actualPixels = true
    #expect(!studio.nativeReady)
    await studio.refresh()
    #expect(studio.nativeReady)
    let image = try #require(studio.proofs.first)
    #expect(image.height == 2000 && image.width == 12 && image.bitsPerComponent == 16)
    #expect(ProofLayout.nativeSize(image, scale: 2) == CGSize(width: 6, height: 1000))
    #expect(ProofLayout.nativeSize(image, scale: 1) == CGSize(width: 12, height: 2000))
    studio.adjust.mirrored = true
    #expect(!studio.nativeReady)
    studio.frames[0].rect.size.width = 1900
    await studio.refresh()
    #expect(studio.nativeReady && studio.proofs.first?.height == 1900)
    studio.mode = 2
    #expect(!studio.actualPixels && !studio.nativeReady)
    await studio.refresh()
    #expect(studio.proofs.count == 7 && studio.proofs.first?.height == 540)
    studio.mode = 0
    studio.frames[0].rect = CGRect(x: 0, y: 0, width: 9000, height: 9000)
    #expect(!studio.canInspect)
    studio.actualPixels = true
    #expect(!studio.snapshot.actualPixels)
    studio.resetComparison()
    #expect(!studio.actualPixels)
  }

  @Test @MainActor func filmNumbersKeepGapsAndValidateBeforeWriting() async throws {
    let studio = sample()
    let manager = FileManager.default
    let parent = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(at: parent, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: parent) }
    let folder = parent.appendingPathComponent("dual")
    studio.frames.append(studio.frames[0])
    studio.frames.append(Frame(rect: studio.frames[0].rect, partial: true))
    studio.edits += [studio.edits[0], studio.edits[0]]
    #expect(!studio.useFilmNumbers)
    studio.useFilmNumbers = true
    for first in [1, 99] {
      studio.filmLabel = FilmLabel(first: first, descending: first == 1)
      await #expect(throws: (any Error).self) {
        try await studio.export(indices: [0, 2], format: .both, to: folder)
      }
    }
    studio.filmLabel = FilmLabel(first: 2, descending: true)
    await #expect(throws: (any Error).self) {
      try await studio.export(indices: [0, 0], format: .both, to: folder)
    }
    #expect(try manager.contentsOfDirectory(atPath: parent.path).isEmpty)
    try await studio.export(indices: [0, 2], format: .both, to: folder)
    let files = try manager.contentsOfDirectory(atPath: folder.path).sorted()
    #expect(files == ["00-partial.jpg", "00-partial.tif", "02.jpg", "02.tif"])
    studio.filmLabel = FilmLabel(first: 4, reversed: true)
    let reverse = parent.appendingPathComponent("reverse")
    try await studio.export(indices: [0, 2], format: .jpeg, to: reverse)
    #expect(
      try manager.contentsOfDirectory(atPath: reverse.path).sorted() == [
        "04-partial.jpg", "06.jpg",
      ])
  }

  @Test @MainActor func pairedExportPreservesMetadataAndPublishesAtomically() async throws {
    let studio = sample()
    let manager = FileManager.default
    let parent = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(at: parent, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: parent) }
    let folder = parent.appendingPathComponent("dual")
    studio.frames.append(Frame(rect: studio.frames[0].rect, partial: true))
    studio.edits.append(Adjust(midtone: 0))
    await #expect(throws: (any Error).self) {
      try await studio.export(indices: [0, 1], format: .both, to: folder)
    }
    #expect(try manager.contentsOfDirectory(atPath: parent.path).isEmpty)
    studio.edits[1] = studio.edits[0]
    try await studio.export(indices: [1], format: .both, to: folder)
    let files = try manager.contentsOfDirectory(atPath: folder.path).sorted()
    #expect(files == ["02-partial.jpg", "02-partial.tif"])
    for file in files {
      let output = try RasterIO.read(folder.appendingPathComponent(file))
      #expect(output.dpi == ScanResolution(x: 3200, y: 2400))
      #expect(output.width == 12 && output.height == 2000)
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil))
  @MainActor func fiveFrameRollUsesOnlyNegativeAndExportsPairs() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_ROLL"])
    let root = URL(fileURLWithPath: path)
    let studio = Studio()
    try await studio.install(root.appendingPathComponent("GT-X900-2400.tif"))
    #expect(studio.edits.allSatisfy { $0.autoColor == true })
    try #require(studio.frames.count == 5 && studio.frames.allSatisfy { !$0.partial })
    studio.frames.reverse()
    studio.edits = studio.frames.indices.map {
      Adjust(turns: $0 < 2 ? 0 : 3, mirrored: true, sharpness: 0.5, autoColor: true)
    }
    studio.thumbs = try await RenderPool.thumbnails(
      #require(studio.strip), frames: studio.frames, edits: studio.edits)
    try #require(studio.selectedIndices == Array(0..<5))
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    try await studio.export(indices: studio.selectedIndices, format: .both, to: folder)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 10)
    for index in 0..<5 {
      for ext in ["tif", "jpg"] {
        let output = try RasterIO.read(folder.appendingPathComponent("0\(index + 1).\(ext)"))
        #expect(output.dpi == ScanResolution(x: 2400, y: 2400))
        #expect(max(output.width, output.height) > 3300)
      }
    }
    #expect(studio.mode == Studio.lightTable)
    try render(studio, name: "table")
    for index in [0, 2] {
      studio.openFrame(index)
      await studio.refresh()
      try render(studio, name: "auto-\(index)")
      studio.actualPixels = true
      await studio.refresh()
      #expect(studio.nativeReady)
      try render(studio, name: "detail-\(index)")
    }
  }

  @Test @MainActor func autoResetsColorWithoutChangingFramingOrDetail() async throws {
    let studio = sample()
    let previous = Adjust(
      exposure: 1, cyan: 0.1, turns: 1, mirrored: true, dust: true, sharpness: 0.4)
    studio.adjust = previous
    studio.frames.append(studio.frames[0])
    studio.edits.append(Adjust(negative: false))
    studio.thumbs.append(nil)
    studio.included = [true, true]
    try await studio.autoBalance(indices: studio.selectedIndices)
    #expect(
      studio.adjust == Adjust(turns: 1, mirrored: true, dust: true, sharpness: 0.4, autoColor: true)
    )
    #expect(studio.edits[1] == Adjust(negative: false))
    #expect(studio.thumbs[0] != nil)
    #expect(studio.included == [true, true])
    studio.undoAuto()
    #expect(studio.adjust == previous)
    #expect(studio.edits[1] == Adjust(negative: false))
    await #expect(throws: (any Error).self) { try await studio.autoBalance(indices: [3]) }
  }

  @MainActor private func render(_ studio: Studio, name: String) throws {
    _ = NSApplication.shared
    let host = NSHostingView(
      rootView: Workspace(studio: studio).preferredColorScheme(.dark).tint(amber).frame(
        width: 1200, height: 800))
    host.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(bitmap.pixelsWide >= 1200 && bitmap.pixelsHigh >= 800)
    if let dir = ProcessInfo.processInfo.environment["EMULSION_QA_DIR"] {
      let file = URL(fileURLWithPath: dir).appendingPathComponent(name + ".png")
      let data = try #require(bitmap.representation(using: .png, properties: [:]))
      try data.write(to: file, options: .withoutOverwriting)
    }
  }
}
