import Foundation
import ImageIO
import SwiftUI
import Testing

@testable import Emulsion

struct ContactSheetTests {
  private let frame = Frame(rect: CGRect(x: 1, y: 0, width: 2, height: 3))
  private let strip = Strip(
    image: Raster(width: 3, height: 3, pixels: (0..<27).map { UInt16(1500 + $0 * 2100) }),
    frames: [])

  @Test(arguments: [false, true])
  func preservesGeometryAndPolarity(negativeInput: Bool) throws {
    let edit = Adjust(
      exposure: -0.5, cyan: 0.25, turns: 1, mirrored: true, negative: negativeInput,
      monochrome: true)
    let edited = try ColorEngine.render(strip, frame: frame, adjust: edit, maxSide: 0)
    let positive = try ContactSheet.raster(
      strip, frame: frame, edit: edit, negative: false, maxSide: 100)
    let negative = try ContactSheet.raster(
      strip, frame: frame, edit: edit, negative: true, maxSide: 100)
    #expect(positive.pixels == edited.pixels)
    #expect(negative.width == 3 && negative.height == 2)
    if negativeInput {
      let source = strip.image.pixels
      let cropped = [1, 4, 7, 2, 5, 8].flatMap { source[(3 * $0)..<(3 * $0 + 3)] }
      #expect(negative.pixels == cropped)
    } else {
      #expect(negative.pixels == edited.pixels.map { UInt16.max - $0 })
    }
  }

  @Test func selectionKeepsNumbersAndRejectsInvalidInput() throws {
    let frames = [frame, frame, Frame(rect: frame.rect, partial: true)]
    let edits = [Adjust(), Adjust(), Adjust(turns: 1, negative: false)]
    let sheet = try ContactSheet(
      strip: strip, frames: frames, edits: edits, indices: [0, 2], negative: true)
    #expect(sheet.tiles.map(\.number) == [1, 3])
    #expect(sheet.tiles.map(\.simulated) == [false, true])
    #expect(sheet.tiles.map(\.partial) == [false, true])
    let page = try sheet.render(title: "")
    #expect(page.width == 3600 && page.height == sheet.layout.height)
    for indices in [[], [-1], [3], [1, 1]] {
      #expect(throws: (any Error).self) {
        try ContactSheet(
          strip: strip, frames: frames, edits: edits, indices: indices, negative: false)
      }
    }
    #expect(throws: (any Error).self) {
      try ContactSheet(strip: strip, frames: frames, edits: [], indices: [0], negative: false)
    }
  }

  @Test @MainActor func panelFitsTheMinimumWorkspace() throws {
    _ = NSApplication.shared
    let studio = Studio()
    studio.strip = strip
    studio.frames = [frame]
    studio.edits = [Adjust(negative: false)]
    studio.included = [false]
    let host = NSHostingView(rootView: ContactSheetPanel(studio: studio))
    let size = host.fittingSize
    #expect(size.width > 0 && size.width <= 950)
    #expect(size.height > 0 && size.height <= 620)
    host.frame = CGRect(origin: .zero, size: size)
    host.layoutSubtreeIfNeeded()
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(bitmap.pixelsWide >= Int(size.width))
  }

  @Test(arguments: [1, 2, 3, 4, 5, 6, 7, 15, 36, 64])
  func layoutKeepsEveryPhotoInsideThePage(count: Int) throws {
    let aspects: [CGFloat] = [0.01, 0.64, 1.55, 1, 20]
    let ratios = (0..<count).map { aspects[$0 % aspects.count] }
    let layout = try ContactSheetLayout(aspects: ratios)
    #expect(layout.height <= 4800)
    let paper = CGRect(x: 0, y: 0, width: 3600, height: layout.height)
    try #require(layout.boxes.count == count)
    for (i, box) in layout.boxes.enumerated() {
      #expect(!box.isEmpty && paper.contains(box))
      #expect(abs(box.width / box.height - ratios[i]) < 0.0001)
      #expect(!layout.boxes.prefix(i).contains { $0.intersects(box) })
    }
  }

  @Test func jpegMatchesPreviewAndProtectsExistingFiles() throws {
    let sheet = try ContactSheet(
      strip: strip, frames: [frame], edits: [Adjust(turns: 3, negative: false)],
      indices: [0], negative: false)
    let page = try sheet.render(title: String(repeating: "Dải phim 01 ", count: 12))
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).jpg")
    defer { try? FileManager.default.removeItem(at: url) }
    try ContactSheet.write(page, to: url)
    let data = try Data(contentsOf: url)
    #expect(data.starts(with: [0xff, 0xd8]))
    let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
    let jpeg = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    #expect(info?[kCGImagePropertyDPIWidth] as? Double == 300)
    #expect(info?[kCGImagePropertyDPIHeight] as? Double == 300)
    #expect(jpeg.width == page.width && jpeg.height == page.height)
    #expect(jpeg.colorSpace?.name == CGColorSpace.sRGB)
    #expect(throws: (any Error).self) { try ContactSheet.write(page, to: url) }
    #expect(try Data(contentsOf: url) == data)
    #expect(throws: (any Error).self) {
      try ContactSheet.write(page, to: url.appendingPathExtension("tif"))
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_CONTACT_SCAN"] != nil))
  func generateSamples() throws {
    let env = ProcessInfo.processInfo.environment
    let path = try #require(env["EMULSION_CONTACT_SCAN"])
    let output = try #require(env["EMULSION_CONTACT_DIR"])
    let folder = URL(fileURLWithPath: output, isDirectory: true)
    let scan = try RasterIO.read(URL(fileURLWithPath: path))
    let strip = StripDetector.detect(scan)
    let frames: [Frame]
    let edits: [Adjust]
    if let file = env["EMULSION_CONTACT_RECIPE"] {
      let recipe = try Recipe.decode(Data(contentsOf: URL(fileURLWithPath: file)), for: strip.image)
      frames = recipe.frames
      edits = recipe.edits
    } else {
      frames = strip.frames
      try #require(frames.count == 6)
      edits = [1, 2, 2, 1, 1, 1].map { Adjust(turns: $0, mirrored: true) }
    }
    for negative in [false, true] {
      let sheet = try ContactSheet(
        strip: strip, frames: frames, edits: edits, indices: Array(frames.indices),
        negative: negative)
      let page = try sheet.render(
        title: env["EMULSION_CONTACT_TITLE"] ?? tr("Dải phim 01", "Film Strip 01"))
      let name = negative ? "Contact-Negative.jpg" : "Contact-Positive.jpg"
      try ContactSheet.write(page, to: folder.appendingPathComponent(name))
    }
  }
}
