import Foundation
import Testing

@testable import Emulsion

@MainActor struct ScanResumeTests {
  private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private var state: URL { folder.appending(path: "State") }
  private let area = CGRect(x: 10, y: 20, width: 35, height: 40)
  private var files: [URL] { ["one.tif", "two.tif"].map { folder.appending(path: $0) } }

  private var preview: Raster {
    Raster(width: 300, height: 200, pixels: .init(repeating: 10_000, count: 300 * 200 * 3))
  }

  private func plan(single: Bool = false, withPreview: Bool = true) throws -> ScanResumePlan {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let studio = Studio()
    studio.dpi = 1200
    studio.scanBrightness = -1
    studio.filmFormat = .panorama
    if withPreview { studio.previewRaster = preview }
    let areas = [area, area.offsetBy(dx: 50, dy: 0)]
    return try ScanResumePlan(
      studio: studio, regions: single ? [area] : areas, files: single ? [files[0]] : files)
  }

  private func write(_ file: URL, level: UInt16 = 3713) throws {
    let image = Raster(width: 36, height: 48, pixels: Array(repeating: level, count: 36 * 48 * 3))
    try RasterIO.write(image, to: file)
  }

  private func inspect(_ store: ScanResumeStore, plan: ScanResumePlan) {
    store.inspectPreview(preview, dpi: 75, mount: plan.mount, format: plan.format)
    #expect(store.alignment == .matched)
  }

  private func interrupt() async throws -> ScanResumePlan {
    let plan = try plan()
    let store = ScanResumeStore(folder: state)
    do {
      try await store.run(plan, confirmation: .new) { step, _, index, _ in
        if index == 2 { throw CancellationError() }
        try write(step.url)
      }
      Issue.record("Cancelled batch ran to completion.")
    } catch is CancellationError {}
    return try #require(ScanResumeStore(folder: state).queue)
  }

  @Test func interruptedBatchResumesOnlyPendingWorkAndRetainsSettings() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let saved = try await interrupt()
    #expect(saved.completed.count == 1 && saved.format == .panorama && saved.dpi == 1200)
    let original = try Data(contentsOf: files[0])
    let restored = ScanResumeStore(folder: state)
    inspect(restored, plan: saved)
    var calls = [Int]()
    try await restored.run(saved, confirmation: .stationary) { step, rect, index, total in
      calls.append(index)
      #expect(total == 2 && step.brightness == -1)
      #expect(rect == area.offsetBy(dx: 50, dy: 0))
      try write(step.url)
    }
    #expect(calls == [2])
    #expect(try Data(contentsOf: files[0]) == original)
    let ready = ScanResumeStore(folder: state)
    let completed = try #require(ready.queue)
    #expect(completed.isComplete)
    try await ready.run(completed, confirmation: .stationary) { _, _, _, _ in
      Issue.record("A complete queue invoked the scanner.")
    }
    try ready.forget()
    #expect(ScanResumeStore(folder: state).queue == nil)
    #expect(files.allSatisfy { PassProcessor.compatible($0) })
  }

  @Test func singlePersistsBeforeDeviceWorkAndCannotBeReplaced() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let single = try plan(single: true)
    let store = ScanResumeStore(folder: state)
    do {
      try await store.run(single, confirmation: .new) { _, _, _, _ in
        #expect(ScanResumeStore(folder: state).queue == single)
        throw CancellationError()
      }
    } catch is CancellationError {}
    await #expect(throws: (any Error).self) {
      try await store.run(single, confirmation: .new) { _, _, _, _ in Issue.record("Replaced job") }
    }
    try store.forget()
    #expect(!FileManager.default.fileExists(atPath: files[0].path))
  }

  @Test(arguments: ["changed", "missing", "collision", "symlink", "directory"])
  func editsOrConflictsBlockAllDeviceWork(reason: String) async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let saved = try await interrupt()
    let manager = FileManager.default
    if reason == "changed" || reason == "missing" { try manager.removeItem(at: files[0]) }
    if reason == "changed" { try write(files[0], level: 145) }
    if reason == "collision" { try write(files[1]) }
    if reason == "directory" {
      try manager.createDirectory(at: files[1], withIntermediateDirectories: false)
    }
    if reason == "symlink" {
      try manager.createSymbolicLink(
        at: files[1], withDestinationURL: folder.appending(path: "missing"))
    }
    let store = ScanResumeStore(folder: state)
    inspect(store, plan: saved)
    await #expect(throws: (any Error).self) {
      try await store.run(saved, confirmation: .stationary) { _, _, _, _ in
        Issue.record("Unsafe retry")
      }
    }
    #expect(store.queue == saved)
    try store.forget()
    #expect(!store.hasQueue)
  }

  @Test func combinedRestoresOriginalNamesAndRequiresAlignmentAndIRProbe() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let studio = Studio()
    studio.mount = .anr
    studio.scanBrightness = -1
    let pair = ScanPair(folder: folder, mode: .combined)
    #expect(throws: (any Error).self) {
      try ScanResumePlan(studio: studio, regions: [area], pair: pair)
    }
    studio.previewRaster = preview
    let plan = try ScanResumePlan(studio: studio, regions: [area], pair: pair)
    let store = ScanResumeStore(folder: state)
    do {
      try await store.run(plan, confirmation: .new) { step, _, index, _ in
        if index == 1 { try write(step.url) }
        if index == 2 { throw CancellationError() }
      }
    } catch is CancellationError {}
    let restored = ScanResumeStore(folder: state)
    let saved = try #require(restored.queue)
    #expect(saved.pair?.first.resolvingSymlinksInPath() == pair.first.resolvingSymlinksInPath())
    #expect(saved.pair?.infrared?.lastPathComponent == pair.infrared?.lastPathComponent)
    await #expect(throws: (any Error).self) {
      try await restored.run(saved, confirmation: .aligned) { _, _, _, _ in
        Issue.record("Missing fresh preview")
      }
    }
    inspect(restored, plan: saved)
    await #expect(throws: (any Error).self) {
      try await restored.run(saved, confirmation: .stationary) { _, _, _, _ in
        Issue.record("Unaligned")
      }
    }
    var calls = [Int]()
    do {
      try await restored.run(saved, confirmation: .aligned) { step, _, index, total in
        calls.append(index)
        #expect(total == 3)
        if index == 0 { #expect(step.infrared) }
        if index == 2 { try write(step.url) }
        if index == 3 { throw CancellationError() }
      }
    } catch is CancellationError {}
    #expect(calls == [0, 2, 3])
    #expect(ScanResumeStore(folder: state).queue?.completed.count == 2)
  }

  @Test func checkpointCorruptionNeverStartsOrDestroysScans() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let saved = try await interrupt()
    let store = ScanResumeStore(folder: state)
    try Data("corrupt".utf8).write(to: store.file)
    let broken = ScanResumeStore(folder: state)
    #expect(broken.hasQueue && broken.queue == nil)
    await #expect(throws: (any Error).self) {
      try await store.run(saved, confirmation: .stationary) { _, _, _, _ in Issue.record("Changed")
      }
    }
    try broken.forget()
    #expect(PassProcessor.compatible(files[0]))
  }

  @Test func previewComparisonRejectsChangesOnlyInRemainingAreas() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let studio = Studio()
    let blank = Array(repeating: UInt16(10_000), count: 300 * 200 * 3)
    let preview = Raster(width: 300, height: 200, pixels: blank)
    studio.previewRaster = preview
    let plan = try ScanResumePlan(
      studio: studio, regions: [area, area.offsetBy(dx: 50, dy: 0)], files: files)
    let shifted = Raster(
      width: 300, height: 200,
      pixels: blank.indices.map {
        $0 / 3 % 300 < 150 ? 60_000 : 10_000
      })
    #expect(plan.matchesPreview(preview, dpi: 75))
    #expect(!plan.matchesPreview(shifted, dpi: 75))
    let token = UUID()
    try write(plan.stagingStep(token: token).url)
    let partial = try plan.staged(token: token).publish()
    #expect(partial.matchesPreview(shifted, dpi: 75))
    #expect(!partial.matchesPreview(shifted, dpi: 150))
  }

  @Test func rejectsUntrustedValuesEvenWithValidEncoding() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let valid = try plan()
    let data = try PropertyListEncoder().encode(valid)
    let object = try PropertyListSerialization.propertyList(from: data, format: nil)
    let fields = try #require(object as? [String: Any])
    let changes: [String: Any] = [
      "version": 9, "names": ["one.tif", "../unsafe.tif"], "dpi": 75, "mountKey": "USB",
      "completed": [Data([1])], "regions": [], "kind": "combined",
    ]
    for (key, value) in changes {
      let invalid = fields.merging([key: value]) { _, new in new }
      let body = try PropertyListSerialization.data(
        fromPropertyList: invalid, format: .binary, options: 0)
      #expect(throws: (any Error).self) {
        try PropertyListDecoder().decode(ScanResumePlan.self, from: body).validate()
      }
    }
  }

}

extension ScanResumeTests {
  // Finish scanning, then create a competing file before publication to leave the journal
  // exactly at its last durable state before the exclusive rename.
  private func publicationConflict() async throws -> URL {
    let single = try plan(single: true)
    let store = ScanResumeStore(folder: state)
    var staging: URL?
    do {
      try await store.run(single, confirmation: .new) { step, _, _, _ in
        staging = step.url
        #expect(step.url != single.steps[0].url)
        try write(step.url)
        try write(files[0], level: 124)
      }
      Issue.record("Unexpected overwrite of a file created during capture")
    } catch {
      #expect(store.queue?.isComplete == true)
    }
    let source = try #require(staging)
    try #require(source != single.steps[0].url)
    #expect(try RasterIO.read(files[0]).pixels.first == 124)
    return source
  }

  @Test(arguments: ["beforeRename", "afterRename"])
  func interruptionDuringPublicationNeedsNoRecapture(point: String) async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = try await publicationConflict()
    let manager = FileManager.default
    let original = try Data(contentsOf: source)
    try manager.removeItem(at: files[0])
    if point == "afterRename" { try manager.moveItem(at: source, to: files[0]) }
    let restored = ScanResumeStore(folder: state)
    let saved = try #require(restored.queue)
    try await restored.run(saved, confirmation: .stationary) { _, _, _, _ in
      Issue.record("Republishing a verified TIFF must never invoke the scanner")
    }
    #expect(try Data(contentsOf: files[0]) == original)
    #expect(!manager.fileExists(atPath: source.path))
    let reopened = try #require(ScanResumeStore(folder: state).queue)
    #expect(reopened.isComplete && reopened != saved)
    try reopened.checkFiles()
  }

  @Test(arguments: ["replacement", "edited", "collision"])
  func refusesUnverifiedOrConflictingPublication(reason: String) async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let source = try await publicationConflict()
    let manager = FileManager.default
    if reason != "collision" { try manager.removeItem(at: files[0]) }
    if reason == "replacement" {
      try manager.copyItem(at: source, to: files[0])
      try manager.moveItem(at: source, to: folder.appending(path: "original.tif"))
    } else if reason == "edited" {
      let handle = try FileHandle(forWritingTo: source)
      try handle.seekToEnd()
      try handle.write(contentsOf: Data([2]))
      try handle.close()
    }
    let restored = ScanResumeStore(folder: state)
    let saved = try #require(restored.queue)
    await #expect(throws: (any Error).self) {
      try await restored.run(saved, confirmation: .stationary) { _, _, _, _ in
        Issue.record("Conflict triggered scanner")
      }
    }
    #expect(restored.queue == saved)
    if reason == "collision" { #expect(try RasterIO.read(files[0]).pixels.first == 124) }
  }

  @Test func manualReviewDoesNotReportAnUnverifiedMatch() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let single = try plan(single: true, withPreview: false)
    let store = ScanResumeStore(folder: state)
    do {
      try await store.run(single, confirmation: .new) { _, _, _, _ in throw CancellationError() }
    } catch is CancellationError {}
    #expect(!single.matchesPreview(preview, dpi: 75))
    store.inspectPreview(preview, dpi: 75, mount: single.mount, format: single.format)
    #expect(store.alignment == .manual)
    await #expect(throws: (any Error).self) {
      try await store.run(single, confirmation: .stationary) { _, _, _, _ in
        Issue.record("No reference was available")
      }
    }
    try await store.run(single, confirmation: .manual) { step, _, _, _ in try write(step.url) }
    #expect(store.queue?.isComplete == true)
  }

  @Test func mismatchedVolumeIdentityIsNeverAccepted() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let data = try PropertyListEncoder().encode(plan())
    let object = try PropertyListSerialization.propertyList(from: data, format: nil)
    let fields = try #require(object as? [String: Any])
    let invalid = fields.merging(["device": -1]) { _, new in new }
    let changed = try PropertyListSerialization.data(
      fromPropertyList: invalid, format: .binary, options: 0)
    let restored = try PropertyListDecoder().decode(ScanResumePlan.self, from: changed)
    #expect(throws: (any Error).self) { try restored.checkFolder() }
  }
}
