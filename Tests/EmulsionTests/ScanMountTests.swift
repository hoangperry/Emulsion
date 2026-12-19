import Foundation
import SwiftUI
import Testing

@testable import Emulsion

struct ScanMountTests {
  private let pair = CGRect(x: 57.33, y: 166.48, width: 34.7, height: 77.1)

  @Test(arguments: [ScanMount.glass, .anr, .holder])
  func sourceAndFocusApplyToBothPasses(mount: ScanMount) throws {
    for dpi in [75, 150, 2400] {
      let preview = dpi <= 150
      let args = try Scanner.arguments(
        dpi: dpi, rect: preview ? nil : pair, preview: preview, brightness: -1, mount: mount)
      let source = try #require(args.firstIndex(of: "--source"))
      let focus = try #require(args.firstIndex(of: "--focus"))
      let depth = try #require(args.firstIndex(of: "--depth"))
      #expect(args[source + 1] == (mount == .glass ? "TPU8x10" : "Transparency Unit"))
      #expect(args[focus + 1] == (mount == .glass ? "64" : "89"))
      #expect(args[depth + 1] == (preview ? "8" : "16"))
      #expect(args.contains("--preview=yes") == preview)
      #expect(args.contains("--brightness") != preview)
      #expect(args.contains("Positive Film"))
      if !preview {
        #expect(
          Array(args.suffix(8)) == [
            "-l", "57.330", "-t", "166.480", "-x", "34.700", "-y", "77.100",
          ])
      }
    }
  }

  @Test(arguments: [ScanMount.holder, .anr])
  func transparencyUnitUsesItsOwnBedLimits(mount: ScanMount) throws {
    let edge = CGRect(x: 115.16, y: 169.28, width: 34.7, height: 77.1)
    #expect(ScanArea.fits(edge, dpi: 1200, mount: mount))
    for outside in [edge.offsetBy(dx: 0.01, dy: 0), edge.offsetBy(dx: 0, dy: 0.01)] {
      #expect(ScanArea.fits(outside, dpi: 1200))
      #expect(!ScanArea.fits(outside, dpi: 1200, mount: mount))
      #expect(ScanArea.decode(ScanArea.values(outside), mount: mount) == nil)
      #expect(throws: Scanner.Failure.self) {
        try Scanner.arguments(dpi: 1200, rect: outside, mount: mount)
      }
    }
  }

  @Test func holderCaptureRejectsGlassCoordinatesBeforeOpeningTheDevice() async throws {
    let outside = CGRect(x: 159, y: 10, width: 35, height: 100)
    let existing = URL(fileURLWithPath: #filePath)
    do {
      try await Scanner.capture(to: existing, dpi: 2400, rect: outside, mount: .holder)
      Issue.record("Out-of-bounds holder region accepted.")
    } catch let error as Emulsion.Scanner.Failure {
      #expect(
        error.message
          == tr(
            "Vùng quét không hợp lệ. Hãy chọn lại trên ảnh xem trước.",
            "Invalid scan area. Select a new area in the preview."))
    }
  }

  @Test(arguments: [ScanMount.holder, .anr])
  @MainActor func narrowSheetRendersWithAnEmptyBatchWarning(mount: ScanMount) throws {
    _ = NSApplication.shared
    let studio = Studio()
    studio.mount = mount
    studio.capture(preview: false, batch: true)
    #expect(studio.job == nil && studio.error != nil)
    let view = NSHostingView(rootView: ScanSheet(studio: studio))
    view.frame = CGRect(origin: .zero, size: view.fittingSize)
    view.layoutSubtreeIfNeeded()
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    #expect(bitmap.pixelsWide > 0 && bitmap.pixelsHigh > 0)
  }

  @Test @MainActor func changingMountClearsOnlyThePreviousPreviewAndLoadsThePreset() throws {
    let studio = Studio()
    let raster = Raster(width: 1, height: 1, pixels: [0, 1, 2])
    studio.board = try RasterIO.cgImage(raster)
    studio.region = pair
    studio.candidates = [pair]
    studio.previewClipped = true
    studio.elapsed = "Previous"
    studio.mount = .holder
    #expect(studio.board == nil && !studio.previewClipped)
    #expect(studio.region.isEmpty && studio.candidates.isEmpty)
    #expect(studio.elapsed.isEmpty)
    #expect(studio.dpi == 2400 && studio.scanBrightness == -1)
    studio.dpi = 3200
    studio.region = pair
    studio.mount = .holder
    #expect(studio.dpi == 3200 && studio.region == pair)
    studio.mount = .anr
    #expect(studio.dpi == 2400 && studio.scanBrightness == -1)
    #expect(studio.region.isEmpty)
    studio.mount = .glass
    #expect(studio.dpi == 1200 && studio.scanBrightness == 0)
    #expect(studio.region.isEmpty)
  }

  @Test @MainActor func rememberedAreasStaySeparateEvenWhenTheirCoordinatesFitBothBeds() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let glass = CGRect(x: 11, y: 25, width: 42, height: 188)
    defaults.set(ScanArea.values(glass), forKey: "TPU8x10.v1")
    let studio = Studio()
    studio.mount = .holder
    studio.resetForMount(defaults: defaults)
    #expect(studio.remembered == nil)
    studio.region = pair
    studio.rememberArea(defaults: defaults)
    studio.mount = .anr
    studio.resetForMount(defaults: defaults)
    #expect(studio.remembered == nil)
    let anr = CGRect(x: 55, y: 15, width: 44, height: 211)
    studio.region = anr
    studio.rememberArea(defaults: defaults)
    studio.mount = .glass
    studio.resetForMount(defaults: defaults)
    #expect(studio.remembered == glass)
    studio.mount = .holder
    studio.resetForMount(defaults: defaults)
    #expect(studio.remembered == pair)
    #expect(studio.region.isEmpty)
    studio.mount = .anr
    studio.resetForMount(defaults: defaults)
    #expect(studio.remembered == anr)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ANR_TU_PREVIEW"] != nil))
  @MainActor func looseFilmOnTransparencyUnitKeepsPerforationsAndClampsToPreview() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_ANR_TU_PREVIEW"])
    let studio = Studio()
    studio.mount = .anr
    try await studio.usePreview(URL(fileURLWithPath: path), dpi: 150)
    try #require(studio.candidates.count == 1)
    #expect((76...81).contains(studio.region.midX))
    #expect((42...46).contains(studio.region.width))
    #expect((22...25).contains(studio.region.minY))
    #expect(abs(studio.region.maxY - 1453 * 25.4 / 150) < 0.001)
    #expect(ScanArea.fits(studio.region, dpi: 1200, mount: .anr))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_HOLDER_PREVIEW"] != nil))
  @MainActor func detectsRealHolderAperture() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_HOLDER_PREVIEW"])
    let studio = Studio()
    studio.mount = .holder
    try await studio.usePreview(URL(fileURLWithPath: path), dpi: 150)
    #expect(studio.candidates.count == 1)
    #expect(studio.board?.width == 880 && studio.board?.height == 1453)
    #expect(abs(studio.region.midX - pair.midX) < 0.5)
    #expect(abs(studio.region.width - pair.width) < 0.5)
    #expect(studio.region.minY < 17.5 && studio.region.maxY > 242)
    #expect(studio.region.maxY <= 1453 * 25.4 / 150)
    #expect(ScanArea.fits(studio.region, dpi: 1200, mount: .holder))
  }
}
