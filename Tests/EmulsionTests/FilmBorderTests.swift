import Foundation
import Testing

@testable import Emulsion

@Suite(.serialized)
struct FilmBorderTests {
  @Test func histogramCountsOnlyInteriorPixels() {
    let image = Raster(
      width: 4, height: 1,
      pixels: [0, 0, 0, 12000, 12000, 12000, 20480, 20480, 20480, 65535, 65535, 65535])
    let hist = Histogram(image, area: CGRect(x: 0.85, y: 0, width: 2.30, height: 1))
    #expect(hist.low == 0 && hist.high == 0)
    #expect(hist.bins[0].reduce(0, +) == 2)
    let empty = Histogram(Raster(width: 1, height: 1, pixels: []))
    #expect(empty.bins[0].reduce(0, +) == 0)
  }

  @Test func borderPreferenceSurvivesAutoAndRecipes() throws {
    var edit = Adjust()
    #expect(edit.fullBorder != true)
    edit.fullBorder = true
    #expect(edit.balanced.fullBorder == true)
    let encoded = try JSONEncoder().encode(edit)
    #expect(try JSONDecoder().decode(Adjust.self, from: encoded).fullBorder == true)
  }

  private func sample(horizontal: Bool, hole: UInt16, railCount: Int = 2) -> Raster {
    let width = horizontal ? 380 : 390
    let height = horizontal ? 390 : 380
    var pixels = [UInt16](repeating: 65535, count: width * height * 3)
    for u in 20..<370 {
      for v in 0..<380 {
        let i = 3 * (horizontal ? u * width + v : v * width + u)
        let rail = (36..<64).contains(u) || (railCount > 1 && (326..<354).contains(u))
        let open = rail && (14..<34).contains(v * 2 % 95 / 2)
        let scene = (75..<315).contains(u) && (10..<370).contains(v)
        for c in 0..<3 {
          let density = scene ? (3500 + (u * 37 + v * 23) % 14600) : 0
          pixels[i + c] = open ? hole : UInt16(46000 - c * 10500 - density)
        }
      }
    }
    return Raster(width: width, height: height, pixels: pixels)
  }

  @Test(arguments: [true, false])
  func singleNegativeSamplesOnlyPicture(horizontal: Bool) throws {
    let strip = StripDetector.detect(sample(horizontal: horizontal, hole: 65535))
    let dimmer = StripDetector.detect(sample(horizontal: horizontal, hole: 52300))
    let frame = try #require(strip.frames.first)
    #expect(strip.singleHorizontal == horizontal)
    let outer = try #require(strip.singleBorder)
    #expect(outer == dimmer.singleBorder)
    #expect(
      outer.size == (horizontal ? CGSize(width: 380, height: 350) : CGSize(width: 350, height: 380))
    )
    #expect(outer.contains(frame.rect))
    #expect(frame.rect.width * frame.rect.height < 240 * 360)
    #expect(ScannedFilm.available(strip: strip, frames: [frame], edits: [Adjust()], indices: [0]))
    #expect(
      try FilmBalance.measure(strip).estimatedBase == FilmBalance.measure(dimmer).estimatedBase)
    for auto in [false, true] {
      let settings = Adjust(autoColor: auto, fullBorder: true)
      let crop = try ColorEngine.render(
        strip, frame: frame, adjust: Adjust(autoColor: auto), maxSide: 0)
      let full = try ColorEngine.render(strip, frame: frame, adjust: settings, maxSide: 0)
      let other = try ColorEngine.render(
        dimmer, frame: Frame(rect: outer), adjust: settings, maxSide: 0)
      #expect(full.width == Int(outer.width) && full.height == Int(outer.height))
      guard
        full.width == Int(outer.width) && other.width == full.width && other.height == full.height
      else { continue }
      for raster in [full, other] {
        for u in [30, 320] {
          let openings = (0..<8).filter { k in
            let v = 24 + Int(47.5 * Double(k))
            let center = horizontal ? u * raster.width + v : v * raster.width + u
            let gap = center + (horizontal ? 17 : 17 * raster.width)
            return raster.pixels[center * 3 + 1] > 50000 && raster.pixels[gap * 3 + 1] < 40000
          }
          #expect(openings.count == 8)
        }
      }
      for y in stride(from: 0, to: crop.height, by: 31) {
        let index =
          (y + Int(frame.rect.minY - outer.minY)) * full.width + Int(frame.rect.minX - outer.minX)
        let line = (3 * index)..<(3 * (index + crop.width))
        let start = y * crop.width * 3
        #expect(full.pixels[line].elementsEqual(crop.pixels[start..<(start + crop.width * 3)]))
        #expect(full.pixels[line].elementsEqual(other.pixels[line]))
      }
      let quality = try QualityCheck.inspect(strip, frame: frame, edit: settings, preview: false)
      #expect(quality.summary.count == crop.width * crop.height)
    }
  }

  @Test func oneRailCannotEstablishTheFilmWidth() {
    let strip = StripDetector.detect(sample(horizontal: false, hole: 65535, railCount: 1))
    #expect(strip.singleBorder == nil)
    #expect(strip.frames.first?.rect == CGRect(x: 0, y: 0, width: 390, height: 380))
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"] != nil))
  @MainActor func openSingleRealScan() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"])
    let studio = Studio()
    try await studio.install(URL(fileURLWithPath: path), allowEdgeReading: false, fullBorder: true)
    let strip = try #require(studio.strip)
    let frame = try #require(strip.frames.first)
    #expect(studio.adjust.fullBorder == true)
    #expect(strip.frames.count == 1)
    #expect(strip.singleHorizontal == false)
    let outer = try #require(strip.singleBorder)
    #expect((3200...3400).contains(Int(outer.width)))
    #expect(frame.rect.width < 2300 && frame.rect.height > 3200)
    #expect(outer.height >= frame.rect.height && outer.width > frame.rect.width)
  }

  @Test @MainActor func unverifiedFrameKeepsItsCropAndIsolatesTheFit() async throws {
    let a = sample(horizontal: false, hole: 65535, railCount: 1)
    let b = sample(horizontal: false, hole: 32000, railCount: 1)
    let strip = StripDetector.detect(a)
    let frame = try #require(strip.frames.first)
    let studio = Studio()
    studio.frames = [frame, frame]
    studio.edits = [Adjust(autoColor: true), Adjust(exposure: 1)]
    studio.thumbs = [nil, nil]
    studio.strip = strip
    try await studio.syncBorders(true, indices: [0])
    let edit = studio.adjust
    #expect(edit.fullBorder == true && studio.edits[1].fullBorder == nil)
    #expect(studio.thumbs[0] != nil && studio.thumbs[1] == nil)
    let area = FilmBorder(strip, frame: frame, edit: edit)
    #expect(!area.verified && area.output == frame.rect)
    #expect(area.sample.width < 0.6 * area.output.width)
    let profile = try FilmProfile(name: "Neutral", adjust: Adjust())
    #expect(profile.applying(to: edit).fullBorder == true)
    let data = try Recipe.encode(a, [frame], [edit], [true])
    #expect(try Recipe.decode(data, for: a).edits.first?.fullBorder == true)
    let first = try ColorEngine.render(strip, frame: frame, adjust: edit, maxSide: 0)
    let other = try ColorEngine.render(
      StripDetector.detect(b), frame: frame, adjust: edit, maxSide: 0)
    #expect(first.width == a.width && first.height == a.height)
    let i = first.width * first.height / 2 * 3 + first.width
    #expect(first.pixels[i] == other.pixels[i])
    try await studio.syncBorders(false, indices: [0, 1])
    #expect(studio.edits.allSatisfy { $0.fullBorder == nil })
  }

  @Test(arguments: [0, 1, 2, 3])
  func histogramAvoidsBothRowsAfterMirroredTurns(_ turns: Int) async throws {
    let strip = StripDetector.detect(sample(horizontal: true, hole: 65535))
    let frame = try #require(strip.frames.first)
    let edit = Adjust(turns: turns, mirrored: true, fullBorder: true)
    let result = try await RenderPool.render(
      strip, frames: [frame], edits: [edit], size: 0, measure: true)
    let histogram = try #require(result.first?.histogram)
    let total = histogram.bins[0].reduce(0, +)
    let expected = Int(frame.rect.width * frame.rect.height)
    #expect(abs(total - expected) < 800)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_FULL_SCAN"] != nil))
  func samePictureWithAndWithoutScannedBorders() throws {
    let env = ProcessInfo.processInfo.environment
    let url = URL(fileURLWithPath: try #require(env["EMULSION_FULL_SCAN"]))
    var strip = StripDetector.detect(try RasterIO.read(url))
    strip.balance = try FilmBalance.measure(strip)
    let frame = try #require(strip.frames.first)
    let area = try #require(strip.singleBorder)
    let edit = Adjust(autoColor: true, fullBorder: true)
    let full = try ColorEngine.render(strip, frame: frame, adjust: edit, maxSide: 0)
    let crop = try ColorEngine.render(
      strip, frame: frame, adjust: Adjust(autoColor: true), maxSide: 0)
    let dx = Int(frame.rect.minX - area.minX)
    let dy = Int(frame.rect.minY - area.minY)
    try #require(
      dx >= 0 && dy >= 0 && dx + crop.width <= full.width && dy + crop.height <= full.height)
    let matches = (0..<crop.height).allSatisfy { y in
      let start = ((dy + y) * full.width + dx) * 3
      let src = y * crop.width * 3
      return full.pixels[start..<(start + crop.width * 3)].elementsEqual(
        crop.pixels[src..<(src + crop.width * 3)])
    }
    #expect(matches)
    for x in [full.width * 9 / 100, full.width * 91 / 100] {
      var length = 0
      var holes = 0
      for y in 0..<full.height {
        let i = 3 * (y * full.width + x)
        length = full.pixels[i..<(i + 3)].allSatisfy { $0 > 50000 } ? length + 1 : 0
        if length == full.width / 40 { holes += 1 }
      }
      #expect(holes == 8)
    }
    if let path = env["EMULSION_QA_DIR"] {
      let folder = URL(fileURLWithPath: path)
      try RasterIO.write(full, to: folder.appending(path: "FullBorder-04.jpg"))
      try RasterIO.write(crop, to: folder.appending(path: "Picture-04.jpg"))
      try RasterIO.write(full, to: folder.appending(path: "FullBorder-04.tif"))
      let original = try ColorEngine.render(
        strip, frame: frame, adjust: LoupeGeometry.original(edit), maxSide: 0)
      try RasterIO.write(original, to: folder.appending(path: "Negative-04.jpg"))
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil))
  func realFiveFrameProofs() throws {
    let env = ProcessInfo.processInfo.environment
    let folder = URL(fileURLWithPath: try #require(env["EMULSION_ROLL"]))
    var strip = StripDetector.detect(try RasterIO.read(folder.appending(path: "GT-X900-2400.tif")))
    strip.balance = try FilmBalance.measure(strip)
    let frames = Array(strip.frames.reversed())
    try #require(frames.count == 5)
    let edits = frames.indices.map {
      Adjust(turns: $0 < 2 ? 0 : 3, mirrored: true, sharpness: 0.5, autoColor: true)
    }
    let label = FilmLabel(stock: "KODAK PRO 100", first: 4, format: .full, dxCode: "96-15")
    for (name, negative, edges, roll) in [
      ("positive", false, false, false), ("simulation", true, false, false),
      ("scanned", true, true, false), ("inverted", false, true, false), ("roll", true, false, true),
    ] {
      let sheet = try ContactSheet(
        strip: strip, frames: frames, edits: edits,
        indices: Array(frames.indices), negative: negative, style: .filmstrip, scannedEdges: edges,
        fullRoll: roll, format: .full)
      #expect(sheet.tiles.allSatisfy { $0.dimensions.width > $0.dimensions.height })
      let page = try sheet.render(title: "Frames 04–08", label: label)
      #expect(page.width == 3600)
      if let path = env["EMULSION_QA_DIR"] {
        try ContactSheet.write(page, to: URL(fileURLWithPath: path).appending(path: name + ".jpg"))
      }
    }
  }
}
