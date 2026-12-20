import Foundation
import ImageIO
import Testing

@testable import Emulsion

@MainActor
struct WhiteFrameIntegrationTests {
  private func sample() -> Studio {
    let count = 200 * 140 * 3
    let pixels = (0..<count).map { index -> UInt16 in
      let sample = (index * 7) % 40000
      return UInt16(10000 + sample)
    }
    let scan = Raster(
      width: 200, height: 140, pixels: pixels, dpi: ScanResolution(x: 2400, y: 3200))
    let crop = Frame(rect: CGRect(x: 11, y: 7, width: 180, height: 120))
    let studio = Studio()
    studio.frames = [crop, crop]
    studio.strip = Strip(image: scan, frames: studio.frames)
    studio.edits = [Adjust(turns: 1, mirrored: true), Adjust(negative: false)]
    studio.thumbs = [nil, nil]
    studio.included = [true, true]
    return studio
  }

  @Test func recipesPersistFramingButGradesLeaveItLocal() async throws {
    let studio = sample()
    let strip = try #require(studio.strip)
    let legacy = try Recipe.encode(strip.image, studio.frames, studio.edits, studio.included)
    #expect(legacy.range(of: Data("whiteFrame".utf8)) == nil)
    #expect(try Recipe.decode(legacy, for: strip.image).edits[0].whiteFrame == nil)

    studio.adjust.whiteFrame = true
    let data = try Recipe.encode(strip.image, studio.frames, studio.edits, studio.included)
    #expect(try Recipe.decode(data, for: strip.image).edits == studio.edits)
    #expect(studio.adjust.balanced.whiteFrame == true)
    let profile = try FilmProfile(name: "Grade", adjust: studio.adjust)
    #expect(try profile.encode().range(of: Data("whiteFrame".utf8)) == nil)
    #expect(profile.applying(to: studio.edits[1]).whiteFrame == nil)
    #expect(profile.applying(to: studio.adjust).whiteFrame == true)
    try await studio.syncColors()
    #expect(studio.edits.map(\.whiteFrame) == [true, nil])
    studio.syncWhiteFrames()
    #expect(studio.edits.map(\.whiteFrame) == [true, true])
    studio.included[1] = false
    studio.adjust.whiteFrame = nil
    studio.syncWhiteFrames()
    #expect(studio.edits.map(\.whiteFrame) == [nil, true])
  }

  @Test func individualProofKeepsCropAndHistogramUnframed() async throws {
    let studio = sample()
    let crop = studio.frames[0].rect
    studio.adjust.fullBorder = true
    await studio.refresh()
    let histogram = try #require(studio.histogram)
    #expect(studio.proofs.first?.width == 120)
    studio.adjust.whiteFrame = true
    await studio.refresh()
    let preview = try #require(studio.proofs.first)
    #expect(preview.width > 120 && preview.height > 180)
    #expect(studio.histogram?.bins == histogram.bins)
    #expect(studio.histogram?.high == histogram.high)
    #expect(studio.frames[0].rect == crop)
    #expect(studio.dimensions == "\(preview.width) × \(preview.height) px   ·   3200 × 2400 dpi")
    #expect(studio.thumbs[0]?.width == 120)
    studio.actualPixels = true
    await studio.refresh()
    #expect(studio.nativeReady && studio.proofs.first?.width == preview.width)
    studio.mode = 1
    await studio.refresh()
    #expect(studio.proofs.count == 7 && studio.proofs.allSatisfy { $0.width == 120 })
  }

  @Test func contactSheetsAndOriginalNegativeStayUnframed() throws {
    let studio = sample()
    let strip = try #require(studio.strip)
    studio.adjust.whiteFrame = true
    #expect(LoupeGeometry.original(studio.adjust).whiteFrame == nil)
    for negative in [false, true] {
      let sheet = try ContactSheet(
        strip: strip, frames: studio.frames, edits: studio.edits, indices: [0], negative: negative)
      let tile = try #require(sheet.tiles.first)
      #expect(tile.image.width == Int(tile.dimensions.width))
      #expect(tile.image.height == Int(tile.dimensions.height))
    }
  }

  @Test func positiveInputKeepsFramingThroughReferenceMatching() async throws {
    let studio = sample()
    let strip = try #require(studio.strip)
    studio.index = 1
    let frame = studio.frames[1]
    let reference = try ColorEngine.render(
      strip, frame: frame, adjust: studio.adjust, maxSide: 0)
    studio.adjust.whiteFrame = true
    studio.adjust = try ReferenceMatch.fit(
      strip, frame: frame, adjust: studio.adjust, reference: reference)
    #expect(!studio.adjust.negative && studio.adjust.whiteFrame == true)
    await studio.refresh()
    let preview = try #require(studio.proofs.first)
    #expect(preview.width > reference.width && preview.height > reference.height)
    studio.adjust.whiteFrame = nil
    await studio.refresh()
    #expect(studio.proofs.first?.width == reference.width)
    #expect(studio.proofs.first?.height == reference.height)
  }

  @Test func pairedExportFramesOnlyOptedInPhotosAndMatchesPreview() async throws {
    let studio = sample()
    studio.adjust.whiteFrame = true
    await studio.refresh()
    let proof = try #require(studio.proofs.first)
    let manager = FileManager.default
    let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? manager.removeItem(at: folder) }
    try await studio.export(indices: [0, 1], format: .both, to: folder)
    for ext in ["jpg", "tif"] {
      let file = folder.appendingPathComponent("01." + ext)
      let framed = try RasterIO.read(file)
      #expect(framed.width == proof.width && framed.height == proof.height)
      #expect(framed.width > 120 && framed.height > 180)
      #expect(framed.dpi == ScanResolution(x: 3200, y: 2400))
      let plain = try RasterIO.read(folder.appendingPathComponent("02." + ext))
      #expect(plain.width == 180 && plain.height == 120)
      if ext == "tif" {
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.bitsPerComponent == 16)
        let preview = try RasterIO.unpack(proof, metadata: [:])
        #expect(framed.pixels.elementsEqual(preview.pixels))
      }
    }
  }
}
