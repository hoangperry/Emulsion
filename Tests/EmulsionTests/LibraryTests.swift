import Darwin
import SwiftUI
import Testing

@testable import Emulsion

@MainActor
struct LibraryTests {
  private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString)
  private let raster = Raster(width: 16, height: 10, pixels: Array(repeating: 32000, count: 480))
  private var store: LibraryStore {
    LibraryStore(folder: folder.appendingPathComponent("Emulsion"))
  }

  private func open(_ name: String, in studio: Studio) async throws -> URL {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let source = folder.appendingPathComponent(name)
    try RasterIO.write(raster, to: source)
    try await studio.install(source, allowEdgeReading: false)
    return source
  }

  @Test func persistentRollsRestoreEditsAndSelectionWithoutWritingToSources() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    let first = try await open("first.jpg", in: studio)
    let bytes = try Data(contentsOf: first)
    var roll = LibraryRoll(
      name: "Đà Lạt", stock: "Gold 200", date: "2024-02-29",
      camera: "Nikon F3", lens: "50mm", iso: "200", lab: "Labo")
    let other = LibraryRoll(name: "Huế")
    studio.filmLabel = FilmLabel(stock: "Gold 200", first: 4, descending: true, reversed: true)
    studio.useFilmNumbers = true
    studio.addFrame(CGRect(x: 1, y: 1, width: 10, height: 8))
    studio.included = [false, true]
    studio.adjust.turns = 1
    roll.save(try await LibraryStrip(studio))
    #expect(try store.read().isEmpty)
    try store.write([roll, other], replacing: [])
    let prior = try store.read()
    studio.adjust.mirrored = true
    let edits = studio.edits
    let areas = studio.frames.map(\.rect)
    let label = studio.filmLabel
    roll.save(try await LibraryStrip(studio))
    #expect(roll.strips.count == 1)
    let second = try await open("second.jpg", in: studio)
    roll.save(try await LibraryStrip(studio))
    try store.write([roll, other], replacing: prior)
    let loaded = try store.read()
    #expect(loaded == [roll, other])
    for query in ["lạt", "GOLD", "2024-02", "f3", "50mm", "200", "labo", "first", "second.jpg"] {
      #expect(loaded.filter { $0.matches(query) } == [roll])
    }
    #expect(loaded.filter { $0.matches("hue") } == [other])
    let strip = try #require(loaded.first?.strips.first)
    let reopened = Studio()
    try await strip.reopen(in: reopened)
    #expect(reopened.source == first)
    #expect(reopened.useFilmNumbers && reopened.filmLabel == label)
    #expect(reopened.index == 1)
    #expect(reopened.edits == edits)
    #expect(reopened.included == [false, true])
    #expect(reopened.frames.map(\.rect) == areas)
    #expect(reopened.thumbs.count == 2 && reopened.thumbs[1]?.width == 8)
    #expect(!reopened.allowEdgeReading)
    #expect(reopened.originalThumbs.count == 1)
    try store.write([other], replacing: loaded)
    #expect(try store.read() == [other])
    #expect(try Data(contentsOf: first) == bytes)
    #expect(FileManager.default.fileExists(atPath: second.path))
  }

  @Test func missingOrReplacedPhotoKeepsTheCurrentStripIntact() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    let file = try await open("saved.jpg", in: studio)
    let saved = try await LibraryStrip(studio)
    let active = try await open("working.jpg", in: studio)
    studio.adjust.exposure = 1.2
    let before = studio.snapshot
    try FileManager.default.removeItem(at: file)
    await #expect(throws: (any Error).self) { try await saved.reopen(in: studio) }
    try RasterIO.write(Raster(width: 2, height: 1, pixels: [1, 2, 3, 4, 5, 6]), to: file)
    await #expect(throws: (any Error).self) { try await saved.reopen(in: studio) }
    #expect(studio.source == active)
    #expect(studio.snapshot == before)
  }

  @Test func sameSizeReplacementCannotReceiveSavedEdits() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let source = folder.appendingPathComponent("saved.tif")
    // The changed sample is in the final, partial chunk after the first MiB.
    let original = Raster(
      width: 420, height: 420, pixels: Array(repeating: 32000, count: 420 * 420 * 3))
    try RasterIO.write(original, to: source)
    try await studio.install(source, allowEdgeReading: false)
    studio.adjust.exposure = -0.7
    let saved = try await LibraryStrip(studio)
    try store.write([LibraryRoll(name: "West", strips: [saved])], replacing: [])
    let entry = try #require(try store.read().first?.strips.first)
    let active = try await open("working.jpg", in: studio)
    studio.adjust.exposure = 1.2
    let before = studio.snapshot

    var pixels = original.pixels
    pixels[pixels.count - 1] = 65535
    let replacement = Raster(width: original.width, height: original.height, pixels: pixels)
    try FileManager.default.removeItem(at: source)
    try RasterIO.write(replacement, to: source)
    await #expect(throws: Scanner.Failure.self) { try await entry.reopen(in: studio) }
    #expect(studio.source == active)
    #expect(studio.snapshot == before)

    try FileManager.default.removeItem(at: source)
    try RasterIO.write(original, to: source)
    try await entry.reopen(in: studio)
    #expect(studio.source == source && studio.adjust.exposure == -0.7)
  }

  @Test func competingWriterCannotReplaceCatalogUnderDirectoryLock() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let first = LibraryRoll(name: "First")
    let second = LibraryRoll(name: "Second")
    try store.write([first], replacing: [])
    let directory = store.file.deletingLastPathComponent()
    let descriptor = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
    try #require(descriptor >= 0)
    defer { Darwin.close(descriptor) }
    try #require(flock(descriptor, LOCK_EX | LOCK_NB) == 0)
    #expect(throws: Scanner.Failure.self) { try store.write([second], replacing: [first]) }
    #expect(try store.read() == [first])
    try #require(flock(descriptor, LOCK_UN) == 0)
    try store.write([second], replacing: [first])
    #expect(try store.read() == [second])
  }

  @Test func oneSourceCannotBelongToTwoRolls() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    let source = try await open("saved.tif", in: studio)
    let browser = LibraryBrowser(store: store)
    try await browser.load(source: source)
    let first = LibraryRoll(name: "West", strips: [try await LibraryStrip(studio)])
    try await browser.save(first)
    studio.adjust.exposure = 1
    let second = LibraryRoll(name: "East", strips: [try await LibraryStrip(studio)])
    await #expect(throws: Scanner.Failure.self) { try await browser.save(second) }
    #expect(browser.rolls == [first] && browser.selected == first)
    #expect(try store.read() == [first])
    try await browser.remove(first)
    try await browser.save(second)
    #expect(try store.read() == [second])
  }

  @Test func differentVolumesCanReuseAnInode() {
    let first = LibraryStore.SourceID(device: 1, inode: 31)
    let second = LibraryStore.SourceID(device: 2, inode: 31)
    #expect(Set([first, second]).count == 2)
  }

  @Test func rawSnapshotsRequireACompleteRegularFile() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let file = folder.appendingPathComponent("camera.dng")
    try Data().write(to: file)
    #expect(throws: CocoaError.self) { try CameraImport.snapshot(file) }
    #expect(throws: (any Error).self) { try CameraImport.snapshot(folder) }
    let bytes = Data(repeating: 23, count: 1_048_580)
    try bytes.write(to: file)
    let result = try CameraImport.snapshot(file)
    #expect(result == bytes)
    #expect(throws: CocoaError.self) { try CameraImport.snapshot(file, byteLimit: bytes.count - 1) }
  }

  @Test func fileLinksCannotPutOneScanInTwoRolls() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    let file = try await open("original.tif", in: studio)
    let first = LibraryRoll(name: "One", strips: [try await LibraryStrip(studio)])
    try store.write([first], replacing: [])
    let link = folder.appendingPathComponent("link.tif")
    let hardLink = folder.appendingPathComponent("second.tif")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
    try FileManager.default.linkItem(at: file, to: hardLink)
    for alternate in [link, hardLink] {
      try await studio.install(alternate, allowEdgeReading: false)
      let second = LibraryRoll(name: "Two", strips: [try await LibraryStrip(studio)])
      #expect(throws: Scanner.Failure.self) {
        try store.write([first, second], replacing: [first])
      }
      #expect(try store.read() == [first])
    }
  }

  @Test func rawRestorationUsesOriginalBytesAcrossDecoderChanges() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    _ = try await open("source.tif", in: studio)
    let identity = CameraImport.digest(Data([0, 1, 2]))
    studio.strip?.rawFileDigest = identity
    let saved = try await LibraryStrip(studio)
    var changed = Strip(
      image: Raster(width: 16, height: 10, pixels: Array(repeating: 32001, count: 480)),
      frames: studio.frames)
    changed.rawFileDigest = identity
    let restored = try await saved.decoded(for: changed)
    #expect(restored.areas == studio.frames.map(\.rect))
    changed.rawFileDigest = CameraImport.digest(Data([0, 1, 3]))
    await #expect(throws: Scanner.Failure.self) { try await saved.decoded(for: changed) }
    changed.rawFileDigest = nil
    await #expect(throws: Scanner.Failure.self) { try await saved.decoded(for: changed) }
  }

  @Test func legacyStripRemainsListedWithoutApplyingUnverifiedEdits() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    _ = try await open("original.jpg", in: studio)
    let strip = try await LibraryStrip(studio)
    let encoded = try JSONEncoder().encode(strip)
    var fields = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    fields.removeValue(forKey: "fingerprint")
    let legacy = try JSONDecoder().decode(
      LibraryStrip.self, from: JSONSerialization.data(withJSONObject: fields))
    let roll = LibraryRoll(name: "Legacy", strips: [legacy])
    try store.write([roll], replacing: [])
    #expect(try store.read() == [roll])
    studio.adjust.exposure = 1
    let before = studio.snapshot
    await #expect(throws: Scanner.Failure.self) { try await legacy.reopen(in: studio) }
    #expect(studio.snapshot == before)
  }

  @Test func symbolicLibraryFolderCannotRedirectCatalogWrites() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let target = folder.appendingPathComponent("other")
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(
      at: store.file.deletingLastPathComponent(), withDestinationURL: target)
    #expect(throws: (any Error).self) { try store.write([], replacing: []) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: target.path).isEmpty)
  }

  @Test func invalidInputsAndStaleWritersCannotReplaceACatalog() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    await #expect(throws: (any Error).self) { try await LibraryStrip(Studio()) }
    let roll = LibraryRoll(name: "West")
    try store.write([roll], replacing: [])
    for invalid in [
      LibraryRoll(name: "   "), LibraryRoll(name: "A", date: "2026-02-29"),
      LibraryRoll(name: "A", iso: "-3"), LibraryRoll(name: "A", iso: "0"),
      LibraryRoll(name: "A", lens: "bad\nvalue"),
    ] {
      #expect(throws: (any Error).self) { try store.write([invalid], replacing: [roll]) }
    }
    #expect(throws: (any Error).self) { try store.write([roll, roll], replacing: [roll]) }
    #expect(throws: (any Error).self) { try store.write([], replacing: []) }
    #expect(try store.read() == [roll])
    let sentinel = Data("Unreadable catalog".utf8)
    try sentinel.write(to: store.file)
    #expect(throws: (any Error).self) { try store.read() }
    #expect(throws: (any Error).self) { try store.write([], replacing: [roll]) }
    #expect(try Data(contentsOf: store.file) == sentinel)
  }
}

extension LibraryTests {
  @Test func browserFindsAnOpenStripAndSavesOnlyExplicitChanges() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    let source = try await open("scan.jpg", in: studio)
    let browser = LibraryBrowser(store: store)
    var film = LibraryRoll(name: "Hà Nội")
    let next = LibraryRoll(name: "Sài Gòn")
    await #expect(throws: (any Error).self) { try await browser.save(film) }
    try await browser.load(source: nil)
    #expect(browser.ready && browser.selected == nil)
    #expect(!FileManager.default.fileExists(atPath: store.file.path))
    film.save(try await LibraryStrip(studio))
    try await browser.save(film)
    try await browser.save(next)
    #expect(browser.selected == next)
    browser.query = "sài"
    #expect(browser.visible == [next])
    let reopened = LibraryBrowser(store: store)
    try await reopened.load(source: source)
    #expect(reopened.selected == film)
    film.lab = "Darkroom"
    try await browser.save(film)
    #expect(browser.query.isEmpty && browser.selected == film)
    await #expect(throws: (any Error).self) { try await reopened.remove(next) }
    #expect(reopened.rolls.count == 2)
    try await browser.remove(next)
    #expect(try store.read() == [film])
    #expect(FileManager.default.fileExists(atPath: source.path))
  }

  @Test func invalidIndexAndFilmNumberingCannotProduceUnusableEdits() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    _ = try await open("scan.jpg", in: studio)
    studio.index = -1
    await #expect(throws: (any Error).self) { try await LibraryStrip(studio) }
    studio.index = 0
    studio.addFrame(CGRect(x: 0, y: 0, width: 8, height: 8))
    studio.filmLabel.first = 99
    studio.useFilmNumbers = true
    await #expect(throws: (any Error).self) { try await LibraryStrip(studio) }
    studio.useFilmNumbers = false
    let strip = try await LibraryStrip(studio)
    let repeated = LibraryRoll(name: "Test", strips: [strip, strip])
    #expect(throws: (any Error).self) { try store.write([repeated], replacing: []) }
    let task = Task { try await strip.reopen(in: studio) }
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test func symbolicCatalogCannotReplaceAnExistingFile() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try store.write([], replacing: [])
    let original = folder.appendingPathComponent("original.jpg")
    try FileManager.default.moveItem(at: store.file, to: original)
    let bytes = try Data(contentsOf: original)
    try FileManager.default.createSymbolicLink(at: store.file, withDestinationURL: original)
    #expect(throws: (any Error).self) {
      try store.write([LibraryRoll(name: "Nested")], replacing: [])
    }
    #expect(try Data(contentsOf: original) == bytes)
  }

  @Test func sheetsFitTheMinimumWorkspaceWithAndWithoutImages() async throws {
    _ = NSApplication.shared
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    let browser = LibraryBrowser(store: store)
    try await browser.load(source: nil)
    let blank = NSHostingView(rootView: LibraryPanel(studio: studio, browser: browser))
    #expect(blank.fittingSize.width <= 950 && blank.fittingSize.height <= 620)
    _ = try await open("scan.jpg", in: studio)
    let roll = LibraryRoll(name: "Huế", strips: [try await LibraryStrip(studio)])
    try await browser.save(roll)
    let filled = NSHostingView(rootView: LibraryPanel(studio: studio, browser: browser))
    filled.frame = CGRect(origin: .zero, size: filled.fittingSize)
    filled.layoutSubtreeIfNeeded()
    let bitmap = try #require(filled.bitmapImageRepForCachingDisplay(in: filled.bounds))
    filled.cacheDisplay(in: filled.bounds, to: bitmap)
    #expect(bitmap.pixelsWide >= 800 && bitmap.pixelsHigh >= 500)
    let editor = NSHostingView(
      rootView: LibraryEditor(
        roll: roll, creating: true, studio: studio, save: browser.save))
    #expect(editor.fittingSize.width <= 950 && editor.fittingSize.height <= 620)
  }
}
