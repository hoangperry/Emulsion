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

  @Test func thinLinesAverageWithinEachCropWithoutSamplingItsNeighbors() throws {
    let image = Raster(
      width: 8, height: 4,
      pixels: (0..<32).flatMap { i -> [UInt16] in
        let x = i % 8
        if x == 0 || x == 7 { return [65535, 65535, 65535] }
        let value: UInt16 = x.isMultiple(of: 2) ? 60000 : 0
        return [value, 0, 3000]
      })
    let crop = Frame(rect: CGRect(x: 1, y: 0, width: 6, height: 4))
    let scan = Strip(image: image, frames: [crop])
    let proof = try ContactSheet.raster(
      scan, frame: crop, edit: Adjust(turns: 1, negative: false), negative: false, maxSide: 3)
    #expect(proof.width == 2 && proof.height == 3)
    #expect(proof.pixels == Array(repeating: [UInt16(30000), 0, 3000], count: 6).flatMap { $0 })
    let fractional = try ContactSheet.raster(
      scan, frame: crop, edit: Adjust(negative: false), negative: false, maxSide: 4)
    #expect(fractional.width == 4 && fractional.height == 3)
    #expect([0, 3, 6, 9].map { fractional.pixels[$0] } == [20000, 20000, 40000, 40000])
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

  @Test(arguments: [ContactSheet.Style.classic, .filmstrip], [false, true])
  func slideMarkKeepsAnOpenWindowAndColoredFoot(style: ContactSheet.Style, negative: Bool) throws {
    let sheet = try ContactSheet(
      strip: strip, frames: [frame], edits: [Adjust()], indices: [0],
      negative: negative, style: style)
    let page = try sheet.render(title: "Proof")
    let data = try #require(page.dataProvider?.data)
    let top = style == .classic ? 88 : 55
    let left = Int(ContactSheetLayout.margin)
    try withExtendedLifetime(data) {
      let bytes = try #require(CFDataGetBytePtr(data))
      func sample(_ x: Int, _ y: Int) -> SIMD3<Int> {
        let offset = (top + y) * page.bytesPerRow + (left + x) * 4
        return SIMD3(Int(bytes[offset]), Int(bytes[offset + 1]), Int(bytes[offset + 2]))
      }
      let paper = sample(-10, 28)
      #expect(sample(28, 28) == paper)
      #expect(abs(sample(4, 28).y - paper.y) > 130)
      let stripe = sample(28, 51)
      #expect(stripe.x - stripe.y > 75)
      #expect(sample(28, 4).x - sample(28, 4).y < 30)
    }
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

  @Test(arguments: [ContactSheet.Style.classic, .filmstrip])
  func jpegMatchesPreviewAndProtectsExistingFiles(style: ContactSheet.Style) throws {
    let sheet = try ContactSheet(
      strip: strip, frames: [frame], edits: [Adjust(turns: 3, negative: false)],
      indices: [0], negative: false, style: style)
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

  @Test func filmstripFitsMixedOrientationsAndFullRolls() throws {
    let aspects: [CGFloat] = [2 / 3, 2 / 3, 1.5, 1.5, 1.5]
    for count in 1...64 {
      let ratios = (0..<count).map { aspects[$0 % aspects.count] }
      let layout = try ContactSheetLayout(aspects: ratios, style: .filmstrip)
      let paper = CGRect(x: 0, y: 0, width: 3600, height: layout.height)
      #expect(layout.height <= 4800)
      #expect(layout.boxes.count == count)
      #expect(layout.strips.allSatisfy(paper.contains))
      let rowCounts = layout.strips.map { strip in layout.boxes.filter(strip.contains).count }
      #expect(rowCounts.reduce(0, +) == count)
      if count == 5 { #expect(rowCounts == [3, 2]) }
      if count == 36 { #expect(rowCounts == Array(repeating: 6, count: 6)) }
      for (index, box) in layout.boxes.enumerated() {
        #expect(!box.isEmpty && abs(box.width / box.height - ratios[index]) < 0.0001)
        #expect(!layout.boxes.prefix(index).contains { $0.intersects(box) })
      }
    }
  }

  @Test func filmstripPunchesBothEdgesAndRetainsFrameNumbers() throws {
    let sheet = try ContactSheet(
      strip: strip, frames: [frame, frame, Frame(rect: frame.rect, partial: true)],
      edits: [Adjust(), Adjust(), Adjust(turns: 1, negative: false)], indices: [0, 2],
      negative: true, style: .filmstrip)
    #expect(sheet.tiles.map(\.number) == [1, 3])
    #expect(sheet.tiles.map(\.partial) == [false, true])
    #expect(sheet.tiles.map(\.simulated) == [false, true])
    let page = try sheet.render(title: "Dải phim")
    let data = try #require(page.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(data))
    let band = try #require(sheet.layout.strips.first)
    for row in [band.minY + 0.68 * sheet.layout.pitch, band.maxY - 0.68 * sheet.layout.pitch] {
      let offset = Int(row) * page.bytesPerRow
      let light = (Int(band.minX)..<Int(band.maxX)).map { pixels[offset + $0 * 4] > 210 }
      let holes = zip(light, light.dropFirst()).filter { !$0 && $1 }.count
      #expect(holes >= 8)
      #expect(!light[0] && !light[light.count - 1])
    }
  }

  @Test func aShortFinalStripKeepsTheSameMagnification() throws {
    let layout = try ContactSheetLayout(aspects: Array(repeating: 1.5, count: 5), style: .filmstrip)
    let first = try #require(layout.strips.first)
    let last = try #require(layout.strips.last)
    #expect(abs(first.height - last.height) < 1)
    #expect(abs(last.width / first.width - 2 / 3) < 0.01)
    #expect(abs(first.width / layout.pitch - 24) < 0.01)
  }

  @Test func fullRollLeavesUnscannedAndUnselectedPositionsEmpty() throws {
    let frames = Array(repeating: frame, count: 5)
    let sheet = try ContactSheet(
      strip: strip, frames: frames, edits: frames.map { _ in Adjust(negative: false) },
      indices: [0, 2, 4], negative: false, style: .filmstrip, fullRoll: true)
    let label = FilmLabel(first: 4)
    let grid = sheet.layout
    #expect(grid.boxes.count == 40)
    #expect(
      grid.strips.map { band in grid.boxes.filter(band.contains).count } == [6, 6, 6, 6, 6, 6, 4])
    #expect(grid.height <= 4800)
    let page = try sheet.render(title: "Selections", label: label)
    let data = try #require(page.dataProvider?.data)
    let pixels = try #require(CFDataGetBytePtr(data))
    let photos = grid.slots.enumerated().compactMap { i, cell -> Int? in
      let pos = Int(cell.midY) * page.bytesPerRow + Int(cell.midX) * 4
      return pixels[pos] > 24 ? i + 1 : nil
    }
    #expect(photos == [4, 6, 8])
    #expect(throws: (any Error).self) {
      try sheet.render(title: "Outside roll", label: FilmLabel(first: 37))
    }
    let end = FilmLabel(first: 40, descending: true)
    #expect(try sheet.render(title: "Reverse numbering", label: end).width == 3600)
  }

  @Test func densePortraitRollReservesSpaceForPhotos() throws {
    let layout = try ContactSheetLayout(
      aspects: Array(repeating: 2 / 3, count: 64), style: .filmstrip)
    #expect(layout.height <= 4800)
    #expect(layout.boxes.allSatisfy { $0.height >= layout.pitch * 4 })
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
        negative: negative,
        style: env["EMULSION_CONTACT_STYLE"] == "filmstrip" ? .filmstrip : .classic)
      let page = try sheet.render(
        title: env["EMULSION_CONTACT_TITLE"] ?? tr("Dải phim 01", "Film Strip 01"))
      let name = negative ? "Contact-Negative.jpg" : "Contact-Positive.jpg"
      try ContactSheet.write(page, to: folder.appendingPathComponent(name))
    }
  }
}
