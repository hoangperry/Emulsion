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
    let rotated = try preview.contactSheet(negative: true, turns: 2)
    let flipped = try #require(rotated.tiles.first?.image.dataProvider?.data)
    let expectedFlip = stride(from: expected.count - 3, through: 0, by: -3).flatMap {
      Array(expected[$0..<($0 + 3)])
    }
    #expect(flipped as Data == expectedFlip.withUnsafeBytes { Data($0) })
    for turns in [1, 3] {
      #expect(throws: (any Error).self) { try preview.contactSheet(negative: false, turns: turns) }
    }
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
    #expect(sheet.tiles.allSatisfy { $0.image.width < $0.image.height })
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

  @Test func fullWidthRescanUsesRealPixelsAndStopsInTheGapBetweenFrames() throws {
    let board = parallelStrips()
    let areas = BedDetector.regions(in: board, dpi: 75)
    let preview = try PreviewSheet(board, dpi: 75, mount: .glass, areas: areas, fullBorder: true)
    let targets = preview.scanAreas(for: [0, 1, 2, 3], dpi: 2400)
    try #require(targets.count == 4)
    #expect(targets[0].maxY <= targets[1].minY + 0.001)
    #expect(targets[0].maxX < targets[2].minX)
    #expect(targets.allSatisfy { abs($0.width - 38) < 0.001 })
    let sheet = try preview.contactSheet(negative: true)
    let tile = try #require(sheet.tiles.first)
    let unit = 25.4 / 75
    let pixels = try #require(tile.image.dataProvider?.data)
    let bounds = targets[0].applying(.init(scaleX: 1 / unit, y: 1 / unit)).integral
    let expected = (Int(bounds.minY)..<Int(bounds.maxY)).flatMap { row in
      let start = (row * board.width + Int(bounds.minX)) * 3
      return Array(board.pixels[start..<(start + Int(bounds.width) * 3)])
    }
    #expect(pixels as Data == expected.withUnsafeBytes { Data($0) })
    #expect(throws: (any Error).self) {
      try PreviewSheet(board, dpi: 75, mount: .holder, areas: areas, fullBorder: true)
    }
  }

  @Test func markingsDoNotSetTheExposureOfAFullBorderPositive() throws {
    let board = parallelStrips()
    let unit = 25.4 / 75
    let box = CGRect(x: 18 * unit, y: 35 * unit, width: 104 * unit, height: 105 * unit)
    func centerPixel(_ input: Raster) throws -> Data {
      let preview = try PreviewSheet(
        input, dpi: 75, mount: .glass, areas: [box], separateFrames: false, fullBorder: true)
      let proof = try preview.contactSheet(negative: false)
      let tile = try #require(proof.tiles.first?.image)
      let bytes = try #require(tile.dataProvider?.data) as Data
      let offset = (tile.height / 2 * tile.width + tile.width / 2) * 6
      return bytes.subdata(in: offset..<(offset + 6))
    }
    var changed = board.pixels
    for y in 35..<140 {
      for x in 18..<30 {
        let offset = 3 * (board.width * y + x)
        changed[offset] = 1000
        changed[offset + 1] = 500
        changed[offset + 2] = 250
      }
    }
    let marked = Raster(width: board.width, height: board.height, pixels: changed)
    #expect(try centerPixel(board) == centerPixel(marked))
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
      if mount != .holder {
        let edges = try PreviewSheet(board, dpi: dpi, mount: mount, areas: areas, fullBorder: true)
        let targets = edges.scanAreas(for: Set(0..<6), dpi: 3200)
        try #require(targets.count == 6)
        #expect(targets.allSatisfy { (37.9...41).contains($0.width) && mount.contains($0) })
        #expect(edges.truncated.contains(5))
        for (a, b) in zip(targets, targets.dropFirst()) {
          // A tilted 38 mm strip can share a narrow wedge of scanner space.
          #expect(a.midY < b.minY && a.maxY < b.midY)
          #expect(a.maxY - b.minY < 3)
        }
        if mount == .glass {
          #expect(targets[0].minX < 300 * 25.4 / 75)
          #expect(targets[0].maxX > 403 * 25.4 / 75)
          #expect(targets[5].minX < 281 * 25.4 / 75)
          #expect(targets[5].maxX > 383 * 25.4 / 75)
        }
      }
    }
  }
}
