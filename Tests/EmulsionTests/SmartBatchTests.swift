import Foundation
import Testing

@testable import Emulsion

struct SmartBatchTests {
  private let frame = CGRect(x: 24, y: 6, width: 26, height: 36)

  private func batch(
    _ regions: [CGRect], strips: [Int]? = nil, selection: Set<Int>? = nil,
    dpi: Int = 2400, mount: ScanMount = .glass, format: FilmFormat = .standard
  ) -> SmartBatch {
    SmartBatch(
      regions: regions, stripIndices: strips ?? Array(repeating: 0, count: regions.count),
      selection: selection ?? Set(regions.indices), dpi: dpi, mount: mount, format: format)
  }

  @Test func groupsOnlyContiguousSelectionsInBedOrderAndEstimatesRawRGB48() {
    let regions = (0..<6).map { frame.offsetBy(dx: 0, dy: Double($0) * 38) }
    let plan = batch(regions, selection: [5, 1, 0, 3, 4])
    #expect(plan.grouped.areas == [regions[0].union(regions[1]), regions[3].union(regions[5])])
    #expect(plan.separate.areas == [regions[0], regions[1], regions[3], regions[4], regions[5]])
    #expect(!plan.grouped.areas.contains { $0.intersects(regions[2]) })
    let expected = 26 * 36 * 5 * pow(2400.0 / 25.4, 2) * 6 / 1_000_000
    #expect(abs(plan.separate.megabytes - expected) < 0.01)
    #expect(plan.grouped.megabytes > plan.separate.megabytes)
  }

  @Test func refusesToJoinTouchingStripsLargeGapsAndDisplacedPhotos() {
    let second = frame.offsetBy(dx: 0, dy: 36)
    let adjacent = [frame, second]
    #expect(batch(adjacent, strips: [0, 1]).grouped.areas == adjacent)
    let missing = [frame, second.offsetBy(dx: 0, dy: 20)]
    #expect(batch(missing).grouped.areas == missing)
    let displaced = [frame, second.offsetBy(dx: 20, dy: 0)]
    #expect(batch(displaced).grouped.areas == displaced)
    #expect(batch(adjacent, format: .fourFive).grouped.areas == adjacent)
  }

  @Test func preservesOverlappingFullBordersOnATiltedHorizontalStrip() {
    let first = CGRect(x: 5, y: 12, width: 40, height: 39)
    let middle = first.offsetBy(dx: 38, dy: 2)
    let last = middle.offsetBy(dx: 38, dy: 2)
    let plan = batch([first, middle, last], mount: .anr)
    #expect(plan.grouped.areas == [first.union(last)])
    #expect(plan.separate.areas == [first, middle, last])
  }

  @Test func splitsRunsAtRealFrameBoundariesBeforeHittingPixelLimit() {
    let regions = (0..<6).map {
      CGRect(x: 12, y: 6 + 38 * $0, width: 38, height: 38)
    }
    let plan = batch(regions, dpi: 3200)
    #expect(!ScanArea.fits(regions[0].union(regions[5]), dpi: 3200))
    #expect(plan.grouped.areas.count > 1)
    #expect(plan.grouped.areas.count < regions.count)
    #expect(plan.grouped.areas.allSatisfy { ScanArea.fits($0, dpi: 3200) })
    for rect in regions {
      #expect(plan.grouped.areas.filter { $0.contains(rect) }.count == 1)
    }
    #expect(plan.separate.areas == regions)
  }

  @Test func preservesLargeSheetsAndUnknownAreasOrSuggestsLowerDPI() throws {
    let sheet = CGRect(origin: .zero, size: ScanMount.glass.bedSize)
    for format in [FilmFormat.eightTen, .standard] {
      let oversized = batch([sheet], dpi: 3200, format: format)
      #expect(oversized.grouped.areas.isEmpty && oversized.separate.areas.isEmpty)
      let lower = try #require(oversized.suggestedDPI)
      #expect(lower <= 1200)
      #expect(batch([sheet], dpi: lower, format: format).grouped.areas == [sheet])
    }
  }

  @Test func rejectsInvalidSelectionsAndOutOfBedRequestsWithoutDroppingFrames() {
    let offBed = frame.offsetBy(dx: 135, dy: 0)
    for plan in [
      batch([frame], selection: []), batch([frame], selection: [0, 1]),
      batch([frame], strips: []), batch([frame], dpi: 75),
      batch([frame, offBed], mount: .holder), batch([frame, .zero]),
      batch([frame], mount: .anr, format: .eightTen),
    ] {
      #expect(plan.grouped.areas.isEmpty && plan.separate.areas.isEmpty)
      #expect(plan.suggestedDPI == nil)
    }
  }

  @Test func acceptsWiderGapsOnMediumFormatFilmWithoutBridgingAMissingFrame() {
    let first = CGRect(x: 10, y: 8, width: 56, height: 56)
    let next = first.offsetBy(dx: 0, dy: 61)
    let far = first.offsetBy(dx: 0, dy: 180)
    let plan = batch([first, next, far], dpi: 1200, format: .sixSix)
    #expect(plan.grouped.areas == [first.union(next), far])
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_PREVIEW_FIXTURES"] != nil))
  func mapsRealScansBackToIntactFramesAndPreservesSkippedAndClippedEdges() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_PREVIEW_FIXTURES"])
    let folder = URL(fileURLWithPath: path)
    let fixtures: [(String, ScanMount)] = [
      ("five-2400/preview.tif", .anr), ("speed/capture-75.tif", .glass),
      ("v850-1/holder-preview.tif", .holder),
    ]
    for (file, mount) in fixtures {
      let dpi = mount == .glass ? 75 : 150
      let board = try RasterIO.read(folder.appendingPathComponent(file))
      let originals = BedDetector.regions(in: board, dpi: dpi, mount: mount)
      let proof = try PreviewSheet(
        board, dpi: dpi, mount: mount, areas: originals, fullBorder: mount != .holder)
      let targets = proof.regions
      try #require(targets.count == 6 && proof.stripIndices.count == targets.count)
      let entire = batch(targets, strips: proof.stripIndices, dpi: 3200, mount: mount)
      #expect(entire.separate.areas == proof.scanAreas(for: Set(targets.indices), dpi: 3200))
      let passes = entire.grouped.areas
      #expect(passes.count < targets.count)
      #expect(passes.allSatisfy { ScanArea.fits($0, dpi: 3200, mount: mount) })
      for rect in targets {
        #expect(passes.contains { $0.insetBy(dx: -0.001, dy: -0.001).contains(rect) })
      }
      let some = batch(targets, strips: proof.stripIndices, selection: [0, 1, 3, 4], mount: mount)
      #expect(some.grouped.areas == [targets[0].union(targets[1]), targets[3].union(targets[4])])
    }
  }
}
