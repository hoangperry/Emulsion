import SwiftUI
import Testing

@testable import Emulsion

struct QualityTests {
  private func sample(
    _ width: Int = 176, _ height: Int = 112,
    tone: (Int, Int) -> UInt16
  ) -> Raster {
    var pixels = [UInt16]()
    for y in 0..<height {
      for x in 0..<width {
        let level = tone(x, y)
        pixels += [level, level, level]
      }
    }
    return Raster(width: width, height: height, pixels: pixels)
  }

  private func inspect(
    _ image: Raster, edit: Adjust = Adjust(negative: false), partial: Bool = false
  )
    throws -> QualityCheck
  {
    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    return try QualityCheck.inspect(
      Strip(image: image, frames: []), frame: Frame(rect: rect, partial: partial),
      edit: edit, preview: true)
  }

  @Test func dustAndClippingFollowOrientationAndDetailProcessing() throws {
    let raster = sample { x, y in
      if x == 30 && y == 65 { return 65535 }
      if abs(x - 50) <= 2 && abs(y - 40) <= 2 { return 0 }
      return x > 110 ? 50000 : 20000
    }
    var edit = Adjust(turns: 1, mirrored: true, negative: false)
    let check = try inspect(raster, edit: edit)
    #expect(check.image?.width == raster.height && check.image?.height == raster.width)
    #expect(check.summary.spots.count == 2)
    #expect(check.summary.spots.contains(CGPoint(x: 65.5, y: 30.5)))
    #expect(check.summary.clippedLow == 25 && check.summary.clippedHigh == 1)
    #expect(check.mask != nil)
    edit.dust = true
    let fixed = try inspect(raster, edit: edit)
    #expect(fixed.summary.spots == check.summary.spots)
    #expect(fixed.summary.clippedHigh == 0)
    #expect(fixed.summary.clippedLow == 25)
  }

  @Test func clippingCountsEachPixelOncePerLimitEvenIfOnlyOneChannelClips() throws {
    let raster = Raster(width: 2, height: 1, pixels: [0, 0, 65535, 100, 65535, 65535])
    let report = try inspect(raster, partial: true).summary
    #expect(report.clippedHigh == 2 && report.clippedLow == 1)
    #expect(report.partial && report.focus == .inconclusive)
    #expect(report.spots.isEmpty && report.edges.isEmpty)
    #expect(throws: (any Error).self) { try inspect(Raster(width: 1, height: 1, pixels: [])) }
  }

  @Test func yellowBandAndBlackMatteRespectRotationButFlatColorsAreIgnored() throws {
    let flat = sample { _, _ in 35000 }
    var pixels = flat.pixels
    for i in 0..<(flat.height * flat.width) {
      if i < flat.width * 5 { pixels[3 * i + 2] = 1000 }
      if i % flat.width < 4 { pixels[3 * i...3 * i + 2] = [0, 0, 0] }
    }
    let raster = Raster(width: flat.width, height: flat.height, pixels: pixels)
    let result = try inspect(raster, edit: Adjust(turns: 1, negative: false))
    #expect(result.summary.edges.contains { $0.side == .right && $0.yellow })
    #expect(result.summary.edges.contains { $0.side == .top && !$0.yellow })
    #expect(try inspect(flat).summary.edges.isEmpty)
    #expect(try inspect(flat, edit: Adjust(yellow: 0.9, negative: false)).summary.edges.isEmpty)
  }

  @Test func focusNeedsMeasurableEdgesAndIgnoresSceneBrightnessAndSharpening() throws {
    let dark = sample { x, _ in x % 2 == 1 ? 1500 : 1000 }
    #expect(try inspect(dark).summary.focus == .inconclusive)
    let crisp = sample { x, _ in x / 24 % 2 == 0 ? 600 : 17000 }
    #expect(try inspect(crisp).summary.focus == .defined)
    let soft = sample { x, _ in UInt16(6000 + 1400 * abs(x % 48 - 24)) }
    #expect(try inspect(soft).summary.focus == .soft)
    let sharpened = Adjust(negative: false, sharpness: 3, radius: 8)
    #expect(try inspect(soft, edit: sharpened).summary.focus == .soft)
  }

  @Test func grainModePreservesEdgesAndReducesNoiseAmplification() throws {
    let image = sample { x, y in
      let noise = ((x * 347 + y * 173) % 1300) - 650
      return UInt16((x < 80 ? 20000 : 44000) + noise)
    }
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let strip = Strip(image: image, frames: [frame])
    for radius in [1, 2, 8] {
      func render(_ mode: Bool?) throws -> [UInt16] {
        let edit = Adjust(negative: false, sharpness: 1, radius: radius, grainAware: mode)
        return try ColorEngine.render(strip, frame: frame, adjust: edit, maxSide: 0).pixels
      }
      let old = try render(nil)
      let protected = try render(true)
      #expect(try render(false) == old)
      let samples = stride(from: 0, to: 3 * 70, by: 3)
      func change(_ values: [UInt16]) -> Int {
        samples.reduce(0) { $0 + abs(Int(values[$1]) - Int(image.pixels[$1])) }
      }
      #expect(change(protected) < change(old) / 3)
      #expect(protected[3 * 79] == old[3 * 79])
      #expect(protected[3 * 80] == old[3 * 80])
    }
  }

  @Test func grainModeRoundTripsAndOldProfilesKeepClassicSharpening() throws {
    let old = try FilmProfile(name: "Classic", adjust: Adjust(sharpness: 0.5))
    let enabled = Adjust(sharpness: 0.5, grainAware: true)
    let current = try FilmProfile(name: "Film", adjust: enabled)
    #expect(try FilmProfile.decode(old.encode()).applying(to: enabled).grainAware == nil)
    #expect(try FilmProfile.decode(current.encode()).applying(to: Adjust()) == enabled)
    #expect(enabled.balanced.grainAware == true)
    let image = sample { _, _ in 5000 }
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let recipe = try Recipe.encode(image, [frame], [enabled], [true])
    #expect(try Recipe.decode(recipe, for: image).edits == [enabled])
  }

  @Test @MainActor func overlaysAndQualityPanelRenderWithInspectionControls() throws {
    _ = NSApplication.shared
    let raster = sample { x, y in
      if x == 70 && y == 22 { return 65535 }
      return y < 4 || x > 171 ? 0 : 32000
    }
    let check = try inspect(raster, partial: true)
    let image = try #require(check.image)
    let studio = Studio()
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    studio.strip = Strip(image: raster, frames: [frame])
    studio.frames = [frame]
    studio.thumbs = [image]
    studio.edits = [Adjust(negative: false)]
    let panel = NSHostingView(rootView: QualityPanel(studio: studio))
    #expect(panel.fittingSize.width >= 900)
    for layer in QualityLayer.allCases {
      let host = NSHostingView(
        rootView: HStack {
          QualityMap(image: image, check: check, layer: layer)
          VStack { QualityReadout(report: check.summary) }.frame(width: 260)
        }.frame(width: 850, height: 520).preferredColorScheme(.dark))
      host.frame = CGRect(x: 0, y: 0, width: 850, height: 520)
      host.layoutSubtreeIfNeeded()
      let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      #expect(bitmap.pixelsWide >= 850 && bitmap.pixelsHigh >= 520)
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_ROLL"] != nil))
  func raisedFilmHasDetailAndBorderWarnings() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_ROLL"])
    let file = URL(fileURLWithPath: path).appendingPathComponent("GT-X900-2400.tif")
    var strip = StripDetector.detect(try RasterIO.read(file))
    strip.balance = try FilmBalance.measure(strip)
    try #require(strip.frames.count == 5)
    for (i, frame) in strip.frames.enumerated() {
      let edit = Adjust(turns: i < 3 ? 3 : 0, mirrored: true, sharpness: 0.5, autoColor: true)
      let result = try QualityCheck.inspect(strip, frame: frame, edit: edit, preview: false)
      #expect(result.summary.focus != .inconclusive)
      #expect(result.image == nil && result.mask == nil)
      #expect(result.summary.spots.count <= 100)
      if i < 3 {
        #expect(result.summary.edges.contains { $0.yellow && $0.side == .top }, "Frame \(i)")
      } else {
        #expect(!result.summary.edges.contains { $0.yellow }, "Frame \(i)")
      }
    }
  }
}
