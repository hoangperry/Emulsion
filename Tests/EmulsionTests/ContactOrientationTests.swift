import Foundation
import Testing

@testable import Emulsion

struct ContactOrientationTests {
  private func scan(vertical: Bool = false) -> Strip {
    let image = Raster(
      width: vertical ? 2 : 11, height: vertical ? 11 : 2,
      pixels: (0..<66).map { UInt16(5000 + $0 * 800) })
    let frames = [0, 4, 8].map { start in
      Frame(
        rect: vertical
          ? CGRect(x: 0, y: start, width: 2, height: 3)
          : CGRect(x: start, y: 0, width: 3, height: 2))
    }
    return Strip(image: image, frames: frames)
  }

  private func check(_ tile: ContactSheet.Tile, scan: Strip, index: Int, expected: Adjust) throws {
    let image = try ColorEngine.render(
      scan, frame: scan.frames[index], adjust: expected, maxSide: 0)
    let pixels = try #require(tile.image.dataProvider?.data)
    #expect(tile.dimensions == CGSize(width: image.width, height: image.height))
    #expect(pixels as Data == image.pixels.withUnsafeBytes { Data($0) })
  }

  @Test(arguments: [false, true], [false, true])
  func physicalOrientationRetainsCropAndColor(vertical: Bool, upsideDown: Bool) throws {
    let strip = scan(vertical: vertical)
    let edits = [
      Adjust(exposure: -0.3, turns: 1, mirrored: true),
      Adjust(cyan: 0.3, turns: 2), Adjust(turns: -1, mirrored: true),
    ]
    for (style, full) in [
      (ContactSheet.Style.classic, false), (.filmstrip, false), (.filmstrip, true),
    ] {
      let sheet = try ContactSheet(
        strip: strip, frames: strip.frames, edits: edits, indices: [0, 1, 2], negative: false,
        style: style, fullRoll: full, rotate180: upsideDown)
      #expect(sheet.tiles.map(\.number) == [1, 2, 3])
      for (index, tile) in sheet.tiles.enumerated() {
        var expected = edits[index]
        expected.turns = ((vertical ? 3 : 0) + (upsideDown ? 2 : 0)) % 4
        expected.mirrored = false
        try check(tile, scan: strip, index: index, expected: expected)
      }
    }
  }

  @Test func reversingAndTurningHaveIndependentEffectsOnRollPlacement() throws {
    let strip = scan(vertical: true)
    let edits = strip.frames.map { _ in Adjust(turns: 2) }
    let label = FilmLabel(first: 4, reversed: true)
    var roll = ProofRoll()
    for (index, halfTurn) in [(2, true), (0, false)] {
      let proof = try ContactSheet(
        strip: strip, frames: strip.frames, edits: edits, indices: [index], negative: false,
        style: .filmstrip, reverseStrip: true, fullRoll: true, rotate180: halfTurn)
      roll = try roll.adding(proof, label: label, name: "Strip \(index)")
    }
    let combined = try roll.sheet()
    #expect(combined.tiles.map(\.number) == [4, 6])
    let first = try #require(combined.tiles.first)
    try check(first, scan: strip, index: 2, expected: Adjust(turns: 1, mirrored: true))
    let last = try #require(combined.tiles.last)
    try check(last, scan: strip, index: 0, expected: Adjust(turns: 3, mirrored: true))
  }

  @Test func negativesIgnoreThePositivePrintRotation() throws {
    let strip = scan()
    let proof = try ContactSheet(
      strip: strip, frames: strip.frames, edits: strip.frames.map { _ in Adjust(turns: 1) },
      indices: [0], negative: true, style: .filmstrip, rotate180: true)
    let tile = try #require(proof.tiles.first)
    try check(tile, scan: strip, index: 0, expected: Adjust(negative: false))
  }

  @Test func positiveImportsKeepTheirEditedOrientation() throws {
    let strip = scan(vertical: true)
    let edit = Adjust(turns: -1, mirrored: true, negative: false)
    for rotated in [false, true] {
      let proof = try ContactSheet(
        strip: strip, frames: strip.frames, edits: [Adjust(), edit, Adjust()], indices: [1],
        negative: false, style: .filmstrip, reverseStrip: true, rotate180: rotated)
      let tile = try #require(proof.tiles.first)
      var expected = edit
      if rotated { expected.turns = 1 }
      try check(tile, scan: strip, index: 1, expected: expected)
    }
  }

  @Test func classicReversalPreservesOriginalFrameCaptions() throws {
    let strip = scan()
    let proof = try ContactSheet(
      strip: strip, frames: strip.frames, edits: strip.frames.map { _ in Adjust() },
      indices: [0, 2], negative: false, style: .classic, reverseStrip: true)
    #expect(proof.tiles.map(\.number) == [3, 1])
    let tile = try #require(proof.tiles.first)
    try check(tile, scan: strip, index: 2, expected: Adjust(mirrored: true))
  }

  @Test func physicalSingleExposureUsesItsKnownStripAxis() throws {
    let image = scan(vertical: true).image
    let frame = Frame(rect: CGRect(x: 0, y: 1, width: 2, height: 3))
    var strip = Strip(image: image, frames: [frame])
    strip.singleHorizontal = true
    let proof = try ContactSheet(
      strip: strip, frames: [frame], edits: [Adjust(turns: 1, fullBorder: true)],
      indices: [0], negative: false, style: .filmstrip)
    let tile = try #require(proof.tiles.first)
    try check(tile, scan: strip, index: 0, expected: Adjust())
  }
}
