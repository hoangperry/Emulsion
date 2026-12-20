import Foundation
import Testing

@testable import Emulsion

struct FullBorderScanTests {
  @Test(arguments: [ScanMount.anr, .glass])
  func widensTightCropsAndKeepsExistingMargins(mount: ScanMount) throws {
    let frame = CGRect(x: 50, y: 40, width: 24, height: 36)
    for box in [frame, CGRect(x: 44, y: 46, width: 36, height: 24)] {
      let scan = try #require(FullBorderScan(box, mount: mount))
      #expect(scan.area == CGRect(x: 43, y: 39, width: 38, height: 38))
      #expect(!scan.truncated)
    }
    let strip = CGRect(x: 30, y: 10, width: 44, height: 221)
    #expect(FullBorderScan(strip, mount: mount)?.area == strip)
    let half = CGRect(x: 25, y: 50, width: 18, height: 24)
    let target = try #require(FullBorderScan(half, mount: mount))
    #expect(target.area.height == 38)
    #expect(target.area.width == 20)
  }

  @Test func clippingUsesTheActualPreviewExtentAndRejectsInvalidInputs() throws {
    let box = CGRect(x: 1, y: 62, width: 24, height: 36)
    let bed = CGRect(x: 0, y: 0, width: 90, height: 98)
    let scan = try #require(FullBorderScan(box, mount: .anr, bed: bed))
    #expect(scan.truncated && scan.area.minX == 0 && scan.area.maxY == 98)
    #expect(scan.area.contains(box) && bed.contains(scan.area))
    #expect(FullBorderScan(box, mount: .holder) == nil)
    #expect(FullBorderScan(.zero, mount: .glass) == nil)
    #expect(FullBorderScan(box.offsetBy(dx: -2, dy: 0), mount: .glass) == nil)
  }

  @Test(arguments: [-0.11, -0.03, 0.03, 0.11], [false, true])
  func rotatedTargetsAlwaysContainEntireExposures(angle: CGFloat, horizontal: Bool) throws {
    let image = Raster(
      width: horizontal ? 100 : 50, height: horizontal ? 50 : 100,
      pixels: .init(repeating: 1, count: 15_000))
    let first =
      horizontal
      ? CGRect(x: 10, y: 13, width: 36, height: 24)
      : CGRect(x: 13, y: 10, width: 24, height: 36)
    let next = first.offsetBy(dx: horizontal ? 38 : 0, dy: horizontal ? 0 : 38)
    let strip = Strip(image: image, frames: [Frame(rect: first), Frame(rect: next)])
    let transform = CGAffineTransform(translationX: 20, y: 25).rotated(by: angle)
    let bed = CGRect(origin: .zero, size: ScanMount.glass.bedSize)
    for i in strip.frames.indices {
      let target = try #require(
        FullBorderScan(strip: strip, index: i, transform: transform, unit: 1, bed: bed))
      let projected = strip.frames[i].rect.insetBy(
        dx: horizontal ? -1 : -7, dy: horizontal ? -7 : -1
      )
      .applying(transform)
      #expect(target.area.insetBy(dx: -0.001, dy: -0.001).contains(projected))
      #expect(!target.truncated)
    }
  }

  @Test @MainActor func manualBatchAndPairUseTheSameSelectionWithoutChangingTheSavedArea() throws {
    let studio = Studio()
    let rect = CGRect(x: 50, y: 40, width: 24, height: 36)
    studio.region = rect
    #expect(studio.scanArea(for: rect) == rect)
    studio.scanFullBorder = true
    let target = studio.scanArea(for: rect)
    #expect(target.width == 38 && target.height == 38 && studio.region == rect)
    let files = ScanPair(folder: URL(fileURLWithPath: "/tmp"), mode: .merge, fullBorder: true)
    #expect(files.fullBorder)
    studio.mount = .holder
    #expect(!studio.scanFullBorder)
    studio.scanFullBorder = true
    studio.region = rect
    #expect(studio.scanArea(for: rect).isEmpty)
    studio.capturePair()
    #expect(studio.job == nil && studio.scanPair == nil)
    studio.capturePreviewFrames([rect])
    #expect(studio.job == nil && studio.error != nil)
  }
}
