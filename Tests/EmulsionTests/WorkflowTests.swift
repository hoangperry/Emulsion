import Foundation
import Testing

@testable import Emulsion

@Test func proofLabelsFollowTheSelectedLanguage() {
  let color = Proof.variants(Adjust(), tone: false, step: 0.08)
  let tone = Proof.variants(Adjust(), tone: true, step: 0.08)
  if AppLanguage.preference().resolved() == .vietnamese {
    #expect(color.map(\.0) == ["Hiện tại", "Cyan", "Đỏ", "Magenta", "Lục", "Vàng", "Lam"])
    #expect(tone.map(\.0) == ["Hiện tại", "Sáng", "Tối", "Mềm", "Gắt", "Nhạt", "Đậm"])
  } else {
    #expect(color.map(\.0) == ["Current", "Cyan", "Red", "Magenta", "Green", "Yellow", "Blue"])
    #expect(
      tone.map(\.0) == [
        "Current", "Brighter", "Darker", "Less Contrast", "More Contrast",
        "Less Saturation", "More Saturation",
      ])
  }
}

@Test(arguments: 0..<4) func mirrorAfterRotation(turn: Int) throws {
  let source = Raster(width: 3, height: 2, pixels: (1...18).map { UInt16($0 * 2000) })
  let frame = Frame(rect: CGRect(x: 0, y: 0, width: 3, height: 2))
  func render(_ mirrored: Bool) throws -> Raster {
    try ColorEngine.render(
      Strip(image: source, frames: [frame]), frame: frame,
      adjust: Adjust(turns: turn, mirrored: mirrored, negative: false), maxSide: 0)
  }
  let normal = try render(false)
  let flipped = try render(true)
  #expect(normal.pixels != flipped.pixels)
  for row in 0..<normal.height {
    for x in 0..<normal.width {
      let a = (row * normal.width + x) * 3
      let b = ((row + 1) * normal.width - 1 - x) * 3
      #expect(normal.pixels[a..<a + 3] == flipped.pixels[b..<b + 3])
    }
  }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_IO_FIXTURE"] != nil))
func sixFrames() throws {
  guard let path = ProcessInfo.processInfo.environment["EMULSION_IO_FIXTURE"] else { return }
  let strip = StripDetector.detect(try RasterIO.read(URL(fileURLWithPath: path)))
  let corrected = strip.corrected
  #expect(corrected)
  try #require(strip.frames.count == 6)
  let gapY = Int((strip.frames[3].rect.maxY + strip.frames[4].rect.minY) / 2)
  let reds = stride(from: 690, through: 1480, by: 20).map { x in
    Int(strip.image.pixels[(gapY * strip.image.width + x) * 3])
  }.sorted()
  let spread = reds[reds.count - 3] - reds[2]
  print("Red spread after compensation", spread)
  #expect(spread < 1700)
  #expect(strip.frames.map(\.partial) == [false, false, false, false, false, true])
  for (index, frame) in strip.frames.enumerated() {
    if let folder = ProcessInfo.processInfo.environment["PROOF_DIR"] {
      let url = URL(fileURLWithPath: folder).appendingPathComponent("frame-\(index+1).jpg")
      try RasterIO.write(
        ColorEngine.render(strip, frame: frame, adjust: Adjust(), maxSide: 900), to: url)
    }
    let variants = Proof.variants(Adjust(), tone: false, step: 0.08)
    #expect(variants.count == 7)
    let raster = try ColorEngine.render(strip, frame: frame, adjust: variants[0].1, maxSide: 360)
    #expect(max(raster.width, raster.height) == 360)
    let brightest = try #require(raster.pixels.max())
    let darkest = try #require(raster.pixels.min())
    #expect(brightest - darkest > 30000)
  }
}
