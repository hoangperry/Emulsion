import SwiftUI
import Testing

@testable import Emulsion

@MainActor
struct CalibrationSessionTests {
  private func smallTIFF(_ url: URL) throws {
    let image = Raster(width: 64, height: 64, pixels: Array(repeating: 32000, count: 64 * 64 * 3))
    try RasterIO.write(image, to: url)
  }

  @Test func cancellationKeepsCompletedMeasurementsAndCleansTemporaryFiles() async throws {
    let studio = Studio()
    studio.region = CGRect(x: 10, y: 20, width: 32, height: 24)
    let session = CalibrationSession(studio: studio)
    var files: [URL] = []
    session.scan(.focus) { file, rect, mount, settings in
      files.append(file)
      #expect(mount == .glass && rect == CGRect(x: 16, y: 26, width: 20, height: 12))
      try smallTIFF(file)
      if settings.focus == 76 { studio.job?.cancel() }
    }
    await studio.job?.value
    #expect(session.samples.count == 1)
    #expect(
      files.count == 2 && files.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    #expect(studio.job == nil && studio.error == nil && session.cancelled)
    #expect(session.suggestion == nil)
  }

  @Test func noRegionBlocksCaptureAndMislabelledFileFails() async throws {
    let studio = Studio()
    let session = CalibrationSession(studio: studio)
    session.scan(.brightness) { _, _, _, _ in Issue.record("Invalid area reached scanner") }
    #expect(studio.job == nil)
    session.inspect([URL(fileURLWithPath: #filePath)])
    await studio.job?.value
    #expect(studio.error != nil && session.samples.isEmpty)
  }

  @Test func brightnessSweepAndEmptyHolderPanelRender() async throws {
    let studio = Studio()
    studio.mount = .holder
    let session = CalibrationSession(studio: studio)
    try render(session, name: "holder")
    studio.region = CGRect(x: 50, y: 40, width: 30, height: 20)
    var levels: [Int] = []
    session.scan(.brightness) { url, _, _, settings in
      levels.append(settings.brightness)
      try smallTIFF(url)
    }
    await studio.job?.value
    #expect(levels == [0, -1, -2])
    #expect(session.samples.count == 3 && session.suggestion == nil)
    try render(session, name: "brightness")
  }

  private func render(_ session: CalibrationSession, name: String) throws {
    _ = NSApplication.shared
    let host = NSHostingView(
      rootView: CalibrationPanel(session: session)
        .environment(\.colorScheme, .dark).tint(amber))
    host.appearance = NSAppearance(named: .darkAqua)
    host.frame = CGRect(origin: .zero, size: host.fittingSize)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(bitmap.pixelsWide >= 804 && bitmap.pixelsHigh >= 570)
    if let path = ProcessInfo.processInfo.environment["EMULSION_QA_DIR"] {
      let url = URL(fileURLWithPath: path).appendingPathComponent("calibration-\(name).png")
      let data = try #require(bitmap.representation(using: .png, properties: [:]))
      try data.write(to: url, options: .withoutOverwriting)
    }
  }

  @Test func applyChangesOnlyScannerSettingsAndResetRestoresMountDefaults() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let studio = Studio()
    studio.mount = .holder
    studio.dpi = 1200
    let session = CalibrationSession(studio: studio, defaults: defaults)
    session.draft = CalibrationProfile(focus: 104, brightness: -2, notch: 3)
    session.apply(save: false)
    #expect(studio.scanBrightness == -2 && studio.calibrationFocus == 104 && studio.dpi == 1200)
    #expect(studio.calibrationNotch == 3)
    #expect(CalibrationProfile.load(mount: .holder, defaults: defaults) == nil)
    session.apply(save: true)
    #expect(CalibrationProfile.load(mount: .holder, defaults: defaults) == session.draft)
    let restored = CalibrationSession(studio: studio, defaults: defaults)
    #expect(restored.draft.notch == 3)
    restored.reset()
    #expect(studio.scanBrightness == -1 && studio.calibrationFocus == nil && studio.dpi == 1200)
    #expect(studio.calibrationNotch == nil)
    #expect(CalibrationProfile.load(mount: .holder, defaults: defaults) == nil)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_SWEEP_DIR"] != nil))
  func replaysRealFocusSweepAndInspectsImportedTIFFs() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_SWEEP_DIR"])
    let root = URL(fileURLWithPath: path)
    let studio = Studio()
    studio.mount = .anr
    studio.calibrationFocus = nil
    studio.scanBrightness = -1
    studio.region = CGRect(x: 50, y: 40, width: 20, height: 12)
    let session = CalibrationSession(studio: studio)
    session.scan(.focus) { file, _, _, settings in
      let suffix = settings.focus == 89 ? "89b" : String(settings.focus)
      let source = root.appendingPathComponent("tu-" + suffix)
      let log = try String(contentsOf: source.appendingPathExtension("log"), encoding: .utf8)
      #expect(log.contains("setting focus to \(settings.focus)"))
      try FileManager.default.copyItem(at: source.appendingPathExtension("tif"), to: file)
    }
    await studio.job?.value
    #expect(studio.error == nil)
    #expect(session.samples.count == 6)
    #expect(session.suggestion == 89)
    #expect(session.selected == 2)
    #expect(session.samples.allSatisfy { !$0.reading.rings })
    try render(session, name: "focus")
    session.draft.brightness = 0
    #expect(session.suggestion == nil)
    let files = ["tu-89a.tif", "tu-89b.tif"].map { root.appendingPathComponent($0) }
    session.inspect(files)
    await studio.job?.value
    #expect(session.samples.count == 2 && session.suggestion == nil)
    #expect(session.samples.first?.label == "tu-89a.tif")
    try render(session, name: "import")
    #expect(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
  }

  @Test func failedSweepStopsAndRemovesPartialCapture() async throws {
    let studio = Studio()
    studio.region = CGRect(x: 30, y: 50, width: 42, height: 16)
    let session = CalibrationSession(studio: studio)
    var attempts: [URL] = []
    session.scan(.brightness) { url, _, _, _ in
      attempts.append(url)
      try self.smallTIFF(url)
      throw CocoaError(.fileWriteUnknown)
    }
    await studio.job?.value
    #expect(studio.error != nil && attempts.count == 1)
    #expect(session.samples.isEmpty && session.suggestion == nil)
    let file = try #require(attempts.first)
    #expect(!FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path))
    session.inspect(Array(repeating: file, count: 13))
    #expect(studio.job == nil && studio.error != nil)
  }
}
