import Foundation
import Testing

@testable import Emulsion

struct FilmFormatTests {
  @Test @MainActor func sizeLabelFollowsTheGuideOrientationAndBedLimits() {
    let studio = Studio()
    studio.mount = .holder
    studio.filmFormat = .fourFive
    studio.placeFrame(landscape: false)
    #expect(studio.frameGuideSize == CGSize(width: 101.6, height: 127))
    studio.placeFrame(landscape: true)
    #expect(studio.frameGuideSize == CGSize(width: 127, height: 101.6))
    studio.filmFormat = .sixSeventeen
    studio.region = CGRect(x: 0, y: 0, width: 100, height: 50)
    #expect(studio.frameGuideSize == CGSize(width: 56, height: 168))
    studio.filmFormat = .eightTen
    studio.region = CGRect(x: 0, y: 0, width: 100, height: 50)
    #expect(studio.frameGuideSize == CGSize(width: 203.2, height: 254))
  }

  @Test @MainActor func oversizedSheetCannotBePinnedAtHighResolution() {
    let studio = Studio()
    studio.mount = .holder
    studio.filmFormat = .fourFive
    studio.previewRaster = Raster(width: 10, height: 10, pixels: Array(repeating: 6000, count: 300))
    studio.region = CGRect(x: 1, y: 1, width: 127, height: 101.6)
    studio.dpi = 3200
    #expect(!studio.canPinArea)
    studio.pinArea()
    #expect(studio.pinnedAreas.isEmpty)
  }

  @Test @MainActor func manuallyPlaceTwoFourByFiveSheetsAndRecoverOriginalDetections() throws {
    let studio = Studio()
    studio.mount = .holder
    studio.filmFormat = .fourFive
    let preview = Raster(width: 10, height: 10, pixels: Array(repeating: 6000, count: 300))
    studio.previewRaster = preview
    let detected = [CGRect(x: 5, y: 5, width: 120, height: 98)]
    studio.candidates = detected
    let upper = try #require(
      FilmFormat.fourFive.frameArea(near: .zero, mount: .holder, landscape: true))
    let lower = try #require(
      FilmFormat.fourFive.frameArea(
        near: CGPoint(x: 90, y: 230), mount: .holder, landscape: true))
    studio.region = upper
    studio.pinArea()
    #expect(!studio.canPinArea)
    studio.pinArea()
    #expect(studio.candidates == [upper])
    studio.region = lower
    studio.pinArea()
    #expect(studio.candidates == [upper, lower])
    let supported = studio.dpi
    studio.dpi = 3200
    #expect(studio.invalidPinIndex == 0)
    #expect(studio.fittingPinDPI == supported)
    studio.dpi = supported
    #expect(studio.invalidPinIndex == nil)
    studio.pinnedAreas.removeAll()
    #expect(studio.candidates == detected)
    studio.pinArea()
    studio.filmFormat = .sixSix
    #expect(studio.pinnedAreas.isEmpty)
    #expect(studio.candidates.isEmpty)
    studio.region = lower
    studio.pinArea()
    studio.clearPreview()
    #expect(!studio.canPinArea && studio.candidates.isEmpty)
  }

  @Test @MainActor func filmLibraryRestoresSheetAsOneUnrotatedNegative() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".tif")
    defer { try? FileManager.default.removeItem(at: file) }
    let image = Raster(width: 160, height: 200, pixels: Array(repeating: 16700, count: 96000))
    try RasterIO.write(image, to: file)
    let studio = Studio()
    try await studio.install(file, fullBorder: true, format: .fourFive)
    let strip = try await LibraryStrip(studio)
    let saved = try JSONDecoder().decode(LibraryStrip.self, from: JSONEncoder().encode(strip))
    let other = Studio()
    try await saved.reopen(in: other)
    #expect(other.installedFormat == .fourFive && !other.allowEdgeReading)
    #expect(other.frames.map(\.rect) == [CGRect(x: 0, y: 0, width: 160, height: 200)])
    #expect(other.adjust.negative && other.adjust.turns == 0)
    #expect(other.adjust.fullBorder != true)
  }

  @Test @MainActor func recipeOpensItsOwnFormatBeforeDetection() async throws {
    let folder = FileManager.default.temporaryDirectory
    let file = folder.appendingPathComponent(UUID().uuidString + ".tif")
    let recipe = file.deletingPathExtension().appendingPathExtension("json")
    defer {
      try? FileManager.default.removeItem(at: recipe)
      try? FileManager.default.removeItem(at: file)
    }
    let image = Raster(width: 160, height: 200, pixels: Array(repeating: 16700, count: 96000))
    try RasterIO.write(image, to: file)
    let crop = Frame(rect: CGRect(x: 2, y: 4, width: 150, height: 190))
    try Recipe.encode(image, [crop], [Adjust()], [true], format: .fourFive).write(to: recipe)
    let studio = Studio()
    studio.load(file, recipe: recipe)
    await studio.job?.value
    #expect(studio.error == nil && studio.installedFormat == .fourFive)
    #expect(studio.frames.map(\.rect) == [crop.rect])
    try await studio.install(file, format: .eightTen)
    await #expect(throws: Scanner.Failure.self) { try await studio.applyRecipe(recipe) }
    #expect(studio.frames.first?.rect != crop.rect)
  }

  @Test func formatsMapToPhysicalMedia() {
    #expect(FilmFormat.allCases.count == 10)
    #expect(FilmFormat.panorama.aperture == CGSize(width: 65, height: 24))
    #expect(FilmFormat.panorama.is35mm)
    #expect(FilmFormat.allCases.filter(\.isMedium).count == 6)
    #expect(FilmFormat.allCases.filter(\.isSheet) == [.fourFive, .eightTen])
    #expect(FilmFormat.fourFive.sheetSize == CGSize(width: 101.6, height: 127))
    #expect(FilmFormat.eightTen.sheetSize == ScanMount.glass.bedSize)
    #expect(FilmFormat.sixSeventeen.aperture.width == 168)
    #expect(FilmFormat.sixTwelve.aperture.width == 112)
  }

  @Test(arguments: FilmFormat.allCases)
  func presetsFitScannerAndRespectAvailableMemory(format: FilmFormat) throws {
    for mount in [ScanMount.glass, .anr, .holder] where format.supports(mount) {
      let area = try #require(format.frameArea(near: .zero, mount: mount, landscape: true))
      #expect(mount.contains(area))
      #expect(ScanArea.fits(area, dpi: format.suggestedDPI(for: mount), mount: mount))
      let moved = try #require(
        format.frameArea(near: CGPoint(x: 202, y: 240), mount: mount, landscape: false))
      #expect(mount.contains(moved))
      #expect(
        moved.size == area.size || moved.size == CGSize(width: area.height, height: area.width))
    }
  }

  @Test func sheetBudgetIsExplicit() {
    let full = CGRect(origin: .zero, size: ScanMount.glass.bedSize)
    #expect(FilmFormat.fittingDPI(full, pixelLimit: 120_000_000) == 1200)
    #expect(FilmFormat.fittingDPI(full, pixelLimit: 71_582_788) == 600)
    #expect(FilmFormat.fittingDPI(full, pixelLimit: 1_000_000) == nil)
    #expect(!FilmFormat.eightTen.supports(.anr))
    #expect(FilmFormat.eightTen.frameArea(near: .zero, mount: .holder, landscape: false) == nil)
    #expect(FilmFormat.fittingDPI(.zero, pixelLimit: 120_000_000) == nil)
    #expect(FilmFormat.standard.areaKey(.glass) == ScanMount.glass.areaKey)
    #expect(FilmFormat.fourFive.areaKey(.glass) != FilmFormat.eightTen.areaKey(.glass))
  }

  @Test @MainActor func switchingToEightTenDoesNotReuseNarrowHolderOrEdges() {
    let studio = Studio()
    studio.mount = .anr
    studio.scanFullBorder = true
    studio.region = CGRect(x: 10, y: 10, width: 34, height: 100)
    studio.filmFormat = .eightTen
    #expect(studio.mount == .glass)
    #expect(!studio.scanFullBorder)
    #expect(studio.region == CGRect(origin: .zero, size: ScanMount.glass.bedSize))
    #expect(studio.dpi <= 1200)
    #expect(studio.installedFormat == .standard)
  }
}
