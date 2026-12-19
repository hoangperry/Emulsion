import Foundation
import SwiftUI
import Testing

@testable import Emulsion

struct PreviewSheetTests {
  private var image: Raster {
    Raster(width: 8, height: 5, pixels: (0..<120).map { UInt16(8000 + 180 * $0) })
  }

  @Test func preservesManualAreaAndRejectsInvalidRequests() throws {
    let unit = 25.4 / 75
    let area = CGRect(x: 1.5 * unit, y: unit, width: 3.4 * unit, height: 2 * unit)
    let preview = try PreviewSheet(image, dpi: 75, mount: .glass, areas: [area])
    #expect(preview.regions == [area])
    let sheet = try preview.contactSheet(negative: true)
    let tile = try #require(sheet.tiles.first)
    #expect(tile.image.width == 4 && tile.image.height == 2)
    let pixels = try #require(tile.image.dataProvider?.data)
    let expected = [1, 2].flatMap { y -> [UInt16] in
      let start = (y * image.width + 1) * 3
      return Array(image.pixels[start..<(start + 12)])
    }
    #expect(pixels as Data == expected.withUnsafeBytes { Data($0) })
    let rotated = try preview.contactSheet(negative: false, exposure: 0.5, turns: 1)
    #expect(rotated.tiles.first?.image.height == 4)
    #expect(throws: (any Error).self) { try preview.contactSheet(negative: false, exposure: .nan) }
    for areas in [[], [.zero], [area.offsetBy(dx: -10, dy: 0)], [area.offsetBy(dx: 10, dy: 0)]] {
      #expect(throws: (any Error).self) {
        try PreviewSheet(image, dpi: 75, mount: .glass, areas: areas)
      }
    }
    #expect(throws: (any Error).self) {
      try PreviewSheet(image, dpi: 600, mount: .glass, areas: [area])
    }
    let malformed = Raster(width: 8, height: 5, pixels: [1])
    #expect(throws: (any Error).self) {
      try PreviewSheet(malformed, dpi: 75, mount: .glass, areas: [area])
    }
  }

  @Test func keepsSeparateStripsInBedOrderAndUsesTheRequestedResolution() throws {
    let board = parallelStrips()
    let areas = BedDetector.regions(in: board, dpi: 75)
    try #require(areas.count == 2)
    let proof = try PreviewSheet(board, dpi: 75, mount: .glass, areas: areas)
    try #require(proof.regions.count == 4)
    let sheet = try proof.contactSheet(negative: false)
    #expect(sheet.tiles.map(\.number) == [1, 2, 3, 4])
    #expect(sheet.tiles.allSatisfy { $0.image.width > $0.image.height })
    let selected = proof.scanAreas(for: [3, 0], dpi: 2400)
    #expect(selected == [proof.regions[0], proof.regions[3]])
    #expect(areas[0].contains(proof.regions[0]))
    #expect(areas[1].contains(proof.regions[3]))
    #expect(proof.scanAreas(for: [1, 4], dpi: 2400).isEmpty)
    #expect(proof.scanAreas(for: [0], dpi: 75).isEmpty)
    let whole = try PreviewSheet(
      board, dpi: 75, mount: .glass, areas: [areas[1]], separateFrames: false)
    #expect(whole.regions == [areas[1]])
    let page = try sheet.render(title: proof.title)
    #expect(page.width == 3600 && page.height == sheet.layout.height)
  }

  private func parallelStrips() -> Raster {
    let width = 304
    let height = 285
    var pixels = [UInt16](repeating: .max, count: width * height * 3)
    for left in [18, 174] {
      for y in 30..<254 {
        for x in left..<(left + 104) {
          let clear = !((left + 16)..<(left + 88)).contains(x) || (y - 30) % 112 < 6
          let value: UInt16 = clear ? 46000 : UInt16(12000 + x * 30 + y * 16)
          let i = (y * width + x) * 3
          pixels[i] = value
          pixels[i + 1] = value / 2
          pixels[i + 2] = value / 3
        }
      }
    }
    return Raster(width: width, height: height, pixels: pixels)
  }

  @Test @MainActor func capturedPreviewSurvivesDeletionOfScanFileUntilMountChanges() async throws {
    _ = NSApplication.shared
    let studio = Studio()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).tif")
    defer { try? FileManager.default.removeItem(at: file) }
    try RasterIO.write(parallelStrips(), to: file)
    try await studio.usePreview(file, dpi: 75)
    try FileManager.default.removeItem(at: file)
    studio.previewDPI = 150
    let raster = try #require(studio.previewRaster)
    let proof = try PreviewSheet(
      raster, dpi: studio.boardDPI, mount: studio.mount, areas: studio.candidates)
    #expect(proof.title.contains("75 dpi"))
    #expect(proof.regions.count == 4)
    let host = NSHostingView(rootView: PreviewPanel(studio: studio))
    let size = host.fittingSize
    #expect(size.width > 0 && size.width <= 950)
    #expect(size.height > 0 && size.height <= 620)
    studio.mount = .holder
    #expect(studio.previewRaster == nil && studio.candidates.isEmpty)
    #expect(studio.job == nil && studio.source == nil)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_PREVIEW_FIXTURES"] != nil))
  func mapsActualPreviewsBackToScannerCoordinates() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_PREVIEW_FIXTURES"])
    let folder = URL(fileURLWithPath: path)
    let fixtures: [(String, ScanMount)] = [
      ("five-2400/preview.tif", .anr), ("speed/capture-75.tif", .glass),
      ("v850-1/holder-preview.tif", .holder),
    ]
    for (file, mount) in fixtures {
      let dpi = mount == .glass ? 75 : 150
      let board = try RasterIO.read(folder.appendingPathComponent(file))
      let areas = BedDetector.regions(in: board, dpi: dpi, mount: mount)
      let proof = try PreviewSheet(board, dpi: dpi, mount: mount, areas: areas)
      try #require(proof.regions.count == 6)
      let sheet = try proof.contactSheet(negative: false)
      #expect(sheet.tiles.map(\.partial) == [false, false, false, false, false, mount != .holder])
      #expect(proof.regions.allSatisfy { ScanArea.fits($0, dpi: 3200, mount: mount) })
      let first = proof.regions[0]
      #expect((24...29).contains(first.width))
      #expect((36...41).contains(first.height))
      if mount == .glass {
        // Raw film edges at rows 160 and 706 span pixels 300…402 and 281…382.
        #expect(abs(first.midX - 119.04) < 0.4)
        #expect(abs(proof.regions[5].midX - 112.44) < 0.4)
      } else if mount == .holder {
        #expect(abs(first.midX - 74.7) < 0.5)
      }
    }
  }
}
