import Foundation
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Emulsion

struct StudioTests {
  let raster = Raster(width: 2, height: 1, pixels: [0, 1, 2, 65535, 32768, 65535])
  let frame = Frame(rect: CGRect(x: 0, y: 0, width: 2, height: 1))

  @Test func histogramUsesTrueEndpoints() {
    let histogram = Histogram(raster)
    #expect(histogram.bins[0][0] == 1)
    #expect(histogram.bins[1][128] == 1)
    #expect(histogram.bins[2][255] == 1)
    #expect(histogram.low == 0.5)
    #expect(histogram.high == 0.5)
  }

  @Test func recipeRoundTripAndBadInput() throws {
    let data = try Recipe.encode(raster, [frame], [Adjust(mirrored: true)], [true])
    let result = try Recipe.decode(data, for: raster)
    #expect(result.frames.first?.rect == frame.rect)
    #expect(result.edits.first?.mirrored == true)
    #expect(result.included == [true])
    let mismatch = Raster(width: 1, height: 2, pixels: raster.pixels)
    #expect(throws: (any Error).self) { try Recipe.decode(data, for: mismatch) }
    for bad in [Adjust(exposure: 8), Adjust(blackPoint: 50, whitePoint: 20)] {
      #expect(throws: (any Error).self) { try Recipe.encode(raster, [frame], [bad], [false]) }
    }
    for rect in [
      CGRect.zero, CGRect(x: -1, y: 0, width: 1, height: 1),
      CGRect(x: 0, y: 0, width: 3, height: 1),
    ] {
      #expect(throws: (any Error).self) {
        try Recipe.encode(raster, [Frame(rect: rect)], [Adjust()], [true])
      }
    }
    #expect(throws: (any Error).self) { try Recipe.encode(raster, [frame], [], [true]) }
    #expect(throws: (any Error).self) { try Recipe.decode(Data(), for: raster) }
  }

  @Test @MainActor func syncAndResetPreserveSelection() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".tif")
    defer { try? FileManager.default.removeItem(at: url) }
    let testImage = Raster(width: 80, height: 80, pixels: (0..<19200).map { UInt16($0 + 5000) })
    try RasterIO.write(testImage, to: url)
    let studio = Studio()
    try await studio.install(url)
    #expect(studio.frames.count == 1)
    studio.adjust = Adjust(exposure: 0.5)
    studio.addFrame(CGRect(x: 3, y: 4, width: 50, height: 50))
    #expect(studio.index == 1)
    studio.adjust = Adjust(turns: 2, mirrored: true)
    studio.index = 0
    try await studio.syncColors()
    #expect(studio.thumbs.allSatisfy { $0 != nil })
    #expect(studio.edits.last == Adjust(exposure: 0.5, turns: 2, mirrored: true))
    studio.included[0] = false
    #expect(studio.selectedIndices == [1])
    studio.removeFrame()
    #expect(studio.frames.count == 1 && studio.index == 0)
    studio.removeFrame()
    #expect(studio.frames.count == 1)
    studio.mode = 1
    await studio.refresh()
    #expect(studio.proofs.count == 7)
    #expect(studio.histogram != nil)
    studio.mode = 0
    await studio.refresh()
    #expect(studio.proofs.count == 1)
    studio.restoreFrames()
    #expect(studio.included == [true])
    #expect(studio.frames.first?.rect.width == 80)
    #expect(studio.error == nil)
  }

  @Test func validatesRememberedAreas() {
    let area = CGRect(x: 20, y: 5, width: 42, height: 215)
    #expect(ScanArea.decode(ScanArea.values(area)) == area)
    for invalid in [[], [0, 0, 0, 0], [0, 0, 500, 200], [0, 0, Double.nan, 200], [1, 2, -1, 2]] {
      #expect(ScanArea.decode(invalid) == nil)
    }
  }

  @Test(arguments: ["jpg", "png"])
  @MainActor func restoresPositiveAndClearsReference(ext: String) async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + "." + ext)
    defer { try? FileManager.default.removeItem(at: file) }
    let type: UTType = ext == "png" ? .png : .jpeg
    let target = try #require(
      CGImageDestinationCreateWithURL(file as CFURL, type.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(target, try RasterIO.cgImage(raster), nil)
    try #require(CGImageDestinationFinalize(target))
    let studio = Studio()
    try await studio.install(file)
    #expect(studio.adjust.negative == false)
    studio.prior = studio.adjust
    studio.reference = studio.thumbs.first ?? nil
    studio.adjust.negative = true
    studio.restoreFrames()
    #expect(studio.adjust.negative == false)
    #expect(studio.reference == nil && studio.prior == nil)
    #expect(studio.frames.map(\.rect) == [frame.rect])
  }

  @Test @MainActor func removingAFrameCannotReuseAnUnrelatedLabComparison() async throws {
    let studio = Studio()
    studio.strip = Strip(image: raster, frames: [frame, frame])
    studio.frames = [frame, frame]
    studio.edits = [Adjust(), Adjust()]
    studio.included = [true, true]
    studio.thumbs = [nil, nil]
    studio.reference = try RasterIO.cgImage(raster)
    studio.prior = Adjust()
    studio.referenceIndex = 0
    studio.removeFrame()
    #expect(studio.reference == nil && studio.prior == nil)
  }

  @Test @MainActor func failedPreviewDiscardsStaleAreas() async throws {
    let studio = Studio()
    studio.board = try RasterIO.cgImage(raster)
    studio.region = CGRect(x: 80, y: 20, width: 45, height: 200)
    studio.candidates = [studio.region]
    studio.previewDPI = 0  // Rejected before opening the scanner.
    studio.previewClipped = true
    studio.capture(preview: true)
    await studio.job?.value
    #expect(studio.error != nil)
    #expect(studio.board == nil && !studio.previewClipped)
    #expect(studio.region.isEmpty && studio.candidates.isEmpty)
  }

  @Test @MainActor func loadsExplicitRecipeWithScan() async throws {
    let studio = Studio()
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: folder) }
    let scan = folder.appendingPathComponent("scan.tif")
    let recipe = folder.appendingPathComponent("roll.json")
    try RasterIO.write(raster, to: scan)
    let edit = Adjust(turns: 1, mirrored: true)
    try Recipe.encode(raster, [frame], [edit], [false]).write(to: recipe)
    studio.load(scan, recipe: recipe)
    await studio.job?.value
    #expect(studio.error == nil)
    #expect(studio.edits == [edit])
    #expect(studio.included == [false])
    #expect(studio.thumbs.first??.height == 2)
    studio.load(scan)
    await studio.job?.value
    #expect(studio.edits == [Adjust(autoColor: true)])
    #expect(studio.included == [true])
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_SCAN_FIXTURES"] != nil))
  @MainActor func previewAndFinalScansAgree() async throws {
    guard let path = ProcessInfo.processInfo.environment["EMULSION_SCAN_FIXTURES"] else { return }
    let studio = Studio()
    let folder = URL(fileURLWithPath: path)
    try await studio.usePreview(folder.appendingPathComponent("anr-preview.tif"), dpi: 75)
    #expect(studio.previewClipped)
    #expect(studio.region.maxX >= 139)
    for dpi in [75, 150] {
      try await studio.usePreview(folder.appendingPathComponent("capture-\(dpi).tif"), dpi: dpi)
      #expect(studio.candidates.count == 1)
      #expect(!studio.previewClipped)
      #expect(studio.boardDPI == dpi)
      #expect(ScanArea.fits(studio.region, dpi: 1200))
      #expect(abs(studio.region.minX - 90.5) < 1 && abs(studio.region.minY - 31) < 1)
    }
    for dpi in [600, 1200] {
      try await studio.install(folder.appendingPathComponent("capture-\(dpi).tif"))
      #expect(studio.frames.map(\.partial) == [false, false, false, false, false, true])
      studio.mode = 3
      await studio.refresh()
      #expect(studio.overview != nil)
      #expect(studio.thumbs.count == 6)
    }
  }

  @Test @MainActor func batchExportIsPublishedOnlyAfterSuccess() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let strip = Strip(image: raster, frames: [frame, frame])
    let studio = Studio()
    studio.frames = strip.frames
    studio.strip = strip
    studio.edits = [Adjust(negative: false), Adjust(midtone: 0)]
    await #expect(throws: (any Error).self) {
      try await studio.export(indices: [0, 1], format: .tiff, to: folder)
    }
    #expect(!FileManager.default.fileExists(atPath: folder.path))
    studio.edits[1] = Adjust(turns: 1, negative: false)
    try await studio.export(indices: [0, 1], format: .tiff, to: folder)
    let second = try RasterIO.read(folder.appendingPathComponent("02.tif"))
    #expect(second.width == 1 && second.height == 2)
    await #expect(throws: (any Error).self) {
      try await studio.export(indices: [0], format: .jpeg, to: folder)
    }
    #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("01.jpg").path))
  }

  @Test @MainActor func studioRendersEveryWorkspaceAndScanSheet() async throws {
    _ = NSApplication.shared
    let studio = Studio()
    try render(Workspace(studio: studio))
    let strip = Strip(image: raster, frames: [frame, Frame(rect: frame.rect, partial: true)])
    studio.strip = strip
    studio.frames = strip.frames
    studio.edits = [Adjust(), Adjust()]
    studio.included = [true, false]
    let image = try RasterIO.cgImage(raster)
    studio.thumbs = [image, image]
    studio.prior = Adjust()
    studio.reference = image
    studio.referenceIndex = 0
    for mode in 0...4 {
      studio.mode = mode
      await studio.refresh()
      try render(Workspace(studio: studio))
    }
    studio.index = 1
    studio.adjust.monochrome = true
    studio.adjust.filmBase = FilmBase(red: 30000, green: 20000, blue: 15000)
    try render(Workspace(studio: studio))
    #expect(studio.scanBrightness == 0)
    try render(ScanSheet(studio: studio))
    studio.scanBrightness = -2
    studio.previewClipped = true
    studio.board = image
    studio.candidates = [
      CGRect(x: 20, y: 20, width: 45, height: 200), CGRect(x: 80, y: 15, width: 45, height: 220),
    ]
    studio.region = studio.candidates[0]
    try render(ScanSheet(studio: studio))
  }

  @MainActor private func render(_ view: some View) throws {
    let host = NSHostingView(rootView: view.frame(width: 1200, height: 800))
    host.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(bitmap.pixelsWide >= 1200 && bitmap.pixelsHigh >= 800)
  }
}
