import Foundation
import Testing

@testable import Emulsion

struct FilmBalanceTests {
  private let mask = FilmBase(red: 58000, green: 36000, blue: 20000)

  // Project a step wedge through the same film mask in every frame. Only the
  // scene's red and blue densities change. Leave clear film around each frame.
  private func negative(
    casts: [Double] = [0.24, -0.24], base: FilmBase? = nil, flat: Bool = false
  ) -> Strip {
    let base = base ?? mask
    let width = 104 * casts.count + 8
    let height = 80
    let blank = [base.red, base.green, base.blue]
    var pixels = Array(repeating: blank, count: width * height).flatMap { $0 }
    let frames = casts.indices.map {
      Frame(rect: CGRect(x: 8 + 104 * $0, y: 8, width: 96, height: 64))
    }
    for (frame, cast) in zip(frames, casts) {
      for y in 0..<64 {
        for x in 0..<96 {
          let step = Double(x / 11 + y / 9)
          let density = flat ? 1.1 : 0.4 + 0.12 * step
          let index = ((Int(frame.rect.minY) + y) * width + Int(frame.rect.minX) + x) * 3
          pixels[index] = UInt16((Double(base.red) * exp(-density - cast)).rounded())
          pixels[index + 1] = UInt16((Double(base.green) * exp(-density)).rounded())
          pixels[index + 2] = UInt16((Double(base.blue) * exp(-density + cast)).rounded())
        }
      }
    }
    return Strip(image: Raster(width: width, height: height, pixels: pixels), frames: frames)
  }

  private func render(
    _ strip: Strip, frame: Int = 0, adjust: Adjust = Adjust(autoColor: true), side: Int = 0
  ) throws -> Raster {
    try ColorEngine.render(strip, frame: strip.frames[frame], adjust: adjust, maxSide: side)
  }

  private func meanRedMinusBlue(_ image: Raster) -> Int {
    let sum = stride(from: 0, to: image.pixels.count, by: 3).reduce(0) { total, i in
      total + Int(image.pixels[i]) - Int(image.pixels[i + 2])
    }
    return sum / (image.width * image.height)
  }

  @Test func preservesOpposingSceneColorsOnTheSameStrip() throws {
    let strip = negative()
    let warm = try render(strip)
    let cool = try render(strip, frame: 1)
    #expect(meanRedMinusBlue(warm) > 4000)
    #expect(meanRedMinusBlue(cool) < -4000)
  }

  @Test func neutralWedgeStaysNeutralAcrossDifferentFilmMasks() throws {
    for base in [mask, FilmBase(red: 48000, green: 26000, blue: 11000)] {
      let image = try render(negative(casts: [0], base: base))
      let pixels = image.pixels
      let last = pixels.count - 3
      #expect(Int(pixels[last]) - Int(pixels[0]) > 25000)
      var previous = 0
      for x in stride(from: 0, to: image.width, by: 11) {
        let i = (image.width * (image.height / 2) + x) * 3
        let red = Int(pixels[i])
        #expect(abs(red - Int(pixels[i + 1])) < 512)
        #expect(abs(red - Int(pixels[i + 2])) < 512)
        #expect(red >= previous)
        previous = red
      }
    }
  }

  @Test func manualBaseOverridesTheClearBorder() throws {
    let strip = negative(casts: [0])
    let selected = FilmBase(red: 46000, green: mask.green, blue: mask.blue)
    let calibrated = try render(strip, adjust: Adjust(filmBase: mask, autoColor: true))
    let changed = try render(strip, adjust: Adjust(filmBase: selected, autoColor: true))
    #expect(meanRedMinusBlue(changed) < meanRedMinusBlue(calibrated))
  }

  @Test func flatNegativeDoesNotStretchToWhite() throws {
    let strip = negative(casts: [0], flat: true)
    let image = try render(strip)
    let sample = image.pixels.prefix(3)
    #expect(sample.allSatisfy { $0 < 60000 })
    #expect(image.pixels.enumerated().allSatisfy { $0.element == sample[$0.offset % 3] })
  }

  @Test func positivesMonochromeAndDisabledBalanceKeepExistingOutput() throws {
    let strip = negative()
    for original in [Adjust(negative: false), Adjust(monochrome: true), Adjust()] {
      var edit = original
      edit.autoColor = !original.negative || original.monochrome
      let before = try render(strip, adjust: original)
      let after = try render(strip, adjust: edit)
      #expect(after.pixels.elementsEqual(before.pixels))
    }
  }

  @Test func previewAndExportAgreeAtTheSameScannerCoordinates() throws {
    let strip = negative()
    let full = try render(strip, frame: 1)
    let preview = try render(strip, frame: 1, side: 24)
    try #require(preview.width == 24 && preview.height == 16)
    for y in 0..<preview.height {
      for x in 0..<preview.width {
        let source = ((4 * y + 2) * full.width + 4 * x + 2) * 3
        let dest = (y * preview.width + x) * 3
        #expect(preview.pixels[dest..<(dest + 3)].elementsEqual(full.pixels[source..<(source + 3)]))
      }
    }
  }

  @Test func cancelledRenderThrowsBeforeReturningAPreview() async {
    let strip = negative()
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try ColorEngine.render(
        strip, frame: strip.frames[0], adjust: Adjust(autoColor: true), maxSide: 24)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }

  @Test(arguments: [true, false, nil] as [Bool?])
  func recipesAndPresetsRetainTheModeIncludingLegacyDocuments(mode: Bool?) throws {
    let strip = negative(casts: [0])
    let edit = Adjust(filmBase: mask, autoColor: mode)
    let recipe = try Recipe.encode(strip.image, strip.frames, [edit], [true])
    let preset = try FilmProfile(name: "Portrait", adjust: edit).encode()
    if mode == nil {
      for bytes in [recipe, preset] {
        let json = try #require(String(data: bytes, encoding: .utf8))
        #expect(!json.contains("autoColor"))
      }
    }
    let restored = try Recipe.decode(recipe, for: strip.image)
    #expect(restored.edits == [edit])
    let profile = try FilmProfile.decode(preset)
    let applied = profile.applying(to: Adjust(autoColor: mode != true))
    #expect(applied.autoColor == mode)
    #expect(applied.filmBase == nil)
  }
}
