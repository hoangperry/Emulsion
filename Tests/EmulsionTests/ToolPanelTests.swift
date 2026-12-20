import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import Emulsion

@MainActor
struct ToolPanelTests {
  @Test func openPickerAcceptsAllNegativeCaptureFormats() {
    for format: UTType in [.tiff, .png, .jpeg, .heic, .heif, .rawImage] {
      #expect(CameraImport.formats.contains(format))
    }
  }

  @Test func negativeLoupeKeepsTheSameDetailUnderThePointer() {
    var edit = Adjust()
    edit.turns = 3
    edit.mirrored = true
    edit.exposure = 1
    edit.dust = true
    let neutral = LoupeGeometry.original(edit)
    #expect(!neutral.negative && !neutral.dust)
    #expect(neutral.turns == 3 && neutral.mirrored)
    #expect(neutral.exposure == 0)
  }

  @Test func recognitionSwitchesModelsOnlyAfterAnError() throws {
    var backup = false
    var attempts = [Bool]()
    let hits = try EdgeReader.withFallback(using: &backup) { fallback in
      attempts.append(fallback)
      if !fallback { throw CocoaError(.featureUnsupported) }
      return [EdgeReader.TextHit(text: "STOCK 200", confidence: 1, frame: 0, reversed: false)]
    }
    #expect(attempts == [false, true])
    #expect(hits.first?.text == "STOCK 200")
    #expect(backup)
    attempts = []
    _ = try EdgeReader.withFallback(using: &backup) { fallback in
      attempts.append(fallback)
      return []
    }
    #expect(attempts == [true])
    attempts = []
    backup = false
    _ = try EdgeReader.withFallback(using: &backup) { fallback in
      attempts.append(fallback)
      return []
    }
    #expect(attempts == [false])
    #expect(throws: CancellationError.self) {
      try EdgeReader.withFallback(using: &backup) { _ in throw CancellationError() }
    }
  }

  @Test func cameraOpenWaitsForCurrentSheetAndPreservesFirstChoice() {
    let studio = Studio()
    let url = URL(fileURLWithPath: "/tmp/camera.jpg")
    studio.panel = .library
    studio.openWhenReady(url, cameraNegative: true)
    studio.openWhenReady(url.deletingPathExtension().appendingPathExtension("png"))
    #expect(!studio.shouldConfirmOpen)
    studio.panel = nil
    #expect(studio.shouldConfirmOpen && studio.pendingCamera)
    #expect(studio.pendingImage == url)
    #expect(studio.job == nil)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_QA_DIR"] != nil))
  func proofingToolsRenderOnSavedScans() async throws {
    let env = ProcessInfo.processInfo.environment
    let folder = URL(fileURLWithPath: try #require(env["EMULSION_QA_DIR"]))
    let work = URL(fileURLWithPath: try #require(env["EMULSION_PREVIEW_FIXTURES"]))
    let roll = URL(fileURLWithPath: try #require(env["EMULSION_ROLL"]))
    let pair = URL(fileURLWithPath: try #require(env["EMULSION_CALIBRATION_DIR"]))
    _ = NSApplication.shared
    let studio = Studio()
    studio.mount = .anr
    studio.previewDPI = 150
    try await studio.usePreview(work.appending(path: "five-2400/preview.tif"), dpi: 150)
    #expect(studio.candidates.count == 1)
    try await snapshot(ScanSheet(studio: studio), "scan", folder)
    let sheet = Studio()
    sheet.mount = .holder
    sheet.filmFormat = .fourFive
    sheet.placeFrame(landscape: true)
    try await snapshot(ScanSheet(studio: sheet), "sheet-4x5", folder)
    sheet.filmFormat = .eightTen
    try await snapshot(ScanSheet(studio: sheet), "sheet-8x10", folder)
    try await snapshot(ScannerDiagnosticPanel(studio: sheet), "scanner-diagnostics", folder)
    try await snapshot(PreviewPanel(studio: studio), "preview-sheet", folder, delay: 1200)
    let merge = PassPanel(
      studio: studio, first: pair.appending(path: "glass-64.tif"),
      second: pair.appending(path: "glass-64-repeat.tif"))
    try await snapshot(merge, "passes", folder, delay: 900)
    try await studio.install(roll.appending(path: "GT-X900-2400.tif"))
    await studio.edgeTask?.value
    #expect(studio.frames.count == 5)
    try await snapshot(EdgePanel(studio: studio), "film-edge", folder)
    for index in studio.edits.indices {
      studio.edits[index].turns = index < 3 ? 3 : 0
      studio.edits[index].mirrored = true
    }
    try await snapshot(QualityPanel(studio: studio), "quality", folder, delay: 3600)
    try await snapshot(FilmLoupePanel(studio: studio), "loupe", folder, delay: 1300)
    let browser = LibraryBrowser(store: LibraryStore(folder: folder.appending(path: "Library")))
    try await browser.load(source: nil)
    let saved = try await LibraryStrip(studio)
    try await browser.save(
      LibraryRoll(name: "Frames 04–08", stock: studio.filmLabel.stockText, strips: [saved]))
    try await snapshot(LibraryPanel(studio: studio, browser: browser), "library", folder)
    let restored = Studio()
    try await saved.reopen(in: restored)
    await restored.edgeTask?.value
    #expect(restored.filmLabel == studio.filmLabel)
    #expect(restored.edits == studio.edits)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_PASS_DIR"] != nil))
  func realThreePassScanProducesRegistered16BitTIFF() async throws {
    let env = ProcessInfo.processInfo.environment
    let folder = URL(fileURLWithPath: try #require(env["EMULSION_PASS_DIR"]))
    let first = folder.appending(path: "A.tif")
    let second = folder.appending(path: "B.tif")
    let infrared = folder.appending(path: "IRminus2.tif")
    let selection = PassSelection(
      first: first, other: second, mode: .combined, infrared: infrared)
    let proof = try await Emulsion.background { try PassPreview(selection) }
    let result = proof.result
    #expect(result.image.dpi == ScanResolution(x: 2400, y: 2400))
    #expect(result.image.width == 1512 && result.image.height == 1512)
    #expect(abs(result.dx) <= 1 && abs(result.dy) <= 1)
    #expect(result.recovered == 0)
    let inspection = try #require(result.inspection)
    #expect(inspection.repairs.contains { abs($0 % 1512 - 298) <= 2 && abs($0 / 1512 - 811) <= 2 })
    #expect(result.count < 1000)
    guard let output = env["EMULSION_QA_DIR"] else { return }
    let destination = URL(fileURLWithPath: output)
    let file = destination.appending(path: "merged-ir.tif")
    try proof.write(to: file)
    #expect(PassProcessor.compatible(file))
    let saved = try RasterIO.read(file)
    #expect(saved.pixels.elementsEqual(result.image.pixels))
    _ = NSApplication.shared
    let panel = PassPanel(
      studio: Studio(), first: first, second: second, mode: .combined, infrared: infrared)
    try await snapshot(panel, "merge-ir", destination, delay: 1800)
  }

  private func snapshot(
    _ view: some View, _ name: String, _ folder: URL, delay: Int = 180
  ) async throws {
    let host = NSHostingView(
      rootView: view.background(Color(white: 0.12)).environment(\.colorScheme, .dark).tint(amber))
    let size = host.fittingSize
    #expect(size.width <= 950 && size.height <= 650)
    let window = NSWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless],
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = host
    window.alphaValue = 0
    window.orderBack(nil)
    defer { window.close() }
    try await Task.sleep(for: .milliseconds(delay))
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    try data.write(to: folder.appending(path: name + ".png"), options: .withoutOverwriting)
  }
}
