import SwiftUI
import Testing

@testable import Emulsion

struct LightTableTests {
  @Test(arguments: [1, 2, 5, 6, 7, 12, 36, 64])
  func stripRowsShowEachFrameOnce(count: Int) {
    let ratios: [CGFloat] = (0..<count).map { $0.isMultiple(of: 2) ? 0.66 : 1.5 }
    for columns in [3, 6] {
      let roll = RollLayout(
        ratios: ratios, columns: columns, viewport: CGSize(width: 900, height: 445))
      #expect(roll.rows.flatMap { $0 } == Array(0..<count))
      for row in roll.rows {
        #expect(row.count <= columns)
        #expect(roll.rowWidth(row) <= 900.01)
        #expect(roll.height > 0)
      }
    }
  }

  @Test @MainActor func changingTheActiveFrameKeepsTheExportSelection() async throws {
    _ = NSApplication.shared
    let studio = Studio()
    let raster = Raster(width: 2, height: 1, pixels: [0, 1, 2, 65535, 32768, 65535])
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 2, height: 1))
    let frames = [frame, Frame(rect: frame.rect, partial: true)]
    studio.strip = Strip(image: raster, frames: frames)
    studio.frames = frames
    studio.edits = [Adjust(negative: false), Adjust(turns: 1, negative: false)]
    studio.thumbs = try await RenderPool.thumbnails(
      #require(studio.strip), frames: frames, edits: studio.edits)
    studio.included = [true, false]
    studio.mode = Studio.lightTable
    await studio.refresh()
    #expect(studio.overview == nil)
    #expect(studio.proofs.isEmpty)
    studio.openFrame(9)
    #expect(studio.mode == Studio.lightTable)
    let host = NSHostingView(rootView: Workspace(studio: studio).frame(width: 950, height: 620))
    host.frame = CGRect(x: 0, y: 0, width: 950, height: 620)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(bitmap.pixelsWide >= 950)
    studio.openFrame(1)
    #expect(studio.index == 1 && studio.mode == 0)
    #expect(studio.included == [true, false])
    #expect(studio.adjust.turns == 1)
    studio.toggleExport(1)
    studio.toggleExport(-1)
    #expect(studio.selectedIndices == [0, 1])
  }
}
