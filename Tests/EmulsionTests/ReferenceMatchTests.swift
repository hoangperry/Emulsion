import Foundation
import Testing

@testable import Emulsion

struct ReferenceMatchTests {
  private let frame = Frame(rect: CGRect(x: 0, y: 0, width: 120, height: 80))

  private func scene(seed: Int = 1) -> Strip {
    let pixels = (0..<9600).flatMap { index -> [UInt16] in
      let x = index % 120
      let y = index / 120
      let tile = (x / 12 + y / 8 * 10 + 1) * seed
      let v = 12000 + Int((sin(Double(tile * 37)) + 1) * 13500)
      return [UInt16(v + 60 * x), UInt16(v + 80 * y), UInt16(v + 3100)]
    }
    return Strip(image: Raster(width: 120, height: 80, pixels: pixels), frames: [frame])
  }

  private func render(_ strip: Strip, _ adjust: Adjust) throws -> Raster {
    try ColorEngine.render(strip, frame: frame, adjust: adjust, maxSide: 0)
  }

  @Test(arguments: 0..<8) func findsOrientationAndImprovesTheGrade(index: Int) throws {
    let strip = scene()
    let target = Adjust(
      exposure: 0.35, contrast: 0.92, saturation: 1.25, cyan: 0.1, magenta: -0.05,
      turns: index % 4, mirrored: index >= 4, negative: false, midtone: 1.12)
    let reference = try render(strip, target)
    let initial = Adjust(turns: 2, mirrored: true, negative: false)
    let result = try ReferenceMatch.fit(strip, frame: frame, adjust: initial, reference: reference)
    #expect(result.isValid)
    #expect(result.turns == target.turns)
    #expect(result.mirrored == target.mirrored)
    let ungraded = try render(
      strip, Adjust(turns: target.turns, mirrored: target.mirrored, negative: false))
    func distance(_ image: Raster) -> Int {
      zip(image.pixels, reference.pixels).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
    }
    let matched = try render(strip, result)
    #expect(distance(matched) < distance(ungraded) / 3)
  }

  @Test func acceptsSmallCropsAndKeepsDetailSettings() throws {
    let strip = scene()
    let crop = Frame(rect: CGRect(x: 6, y: 2, width: 110, height: 74))
    let reference = try ColorEngine.render(
      strip, frame: crop,
      adjust: Adjust(turns: 3, mirrored: true, negative: false), maxSide: 0)
    let initial = Adjust(negative: false, dust: true, sharpness: 0.7, radius: 3)
    let result = try ReferenceMatch.fit(strip, frame: frame, adjust: initial, reference: reference)
    #expect(result.turns == 3 && result.mirrored)
    #expect(result.dust && result.sharpness == 0.7 && result.radius == 3)
    #expect(!result.negative)
  }

  @Test func refusesUnrelatedEmptyAndFlatImages() throws {
    let strip = scene()
    let flat = Raster(width: 120, height: 80, pixels: Array(repeating: 30000, count: 28800))
    let empty = Raster(width: 120, height: 80, pixels: [])
    for image in [scene(seed: 7).image, flat, empty] {
      #expect(throws: (any Error).self) {
        try ReferenceMatch.fit(
          strip, frame: frame, adjust: Adjust(negative: false), reference: image)
      }
    }
  }

  @Test func repeatedNegativeMatchIsStableAndKeepsCalibration() throws {
    let strip = scene()
    let calibration = FilmBase(red: 47000, green: 45000, blue: 44000)
    let target = Adjust(
      exposure: 0.25, gamma: 1.15, turns: 2, monochrome: true, filmBase: calibration)
    let reference = try render(strip, target)
    let first = try ReferenceMatch.fit(strip, frame: frame, adjust: target, reference: reference)
    let second = try ReferenceMatch.fit(strip, frame: frame, adjust: first, reference: reference)
    #expect(first == second)
    #expect(first.negative && first.monochrome)
    #expect(first.gamma == target.gamma && first.filmBase == target.filmBase)
    #expect(first.turns == target.turns && !first.mirrored)
    #expect(first.exposure > 0)
  }

  @Test func honorsCancellationBeforeMatching() async throws {
    let strip = scene()
    let area = frame
    let task = Task {
      withUnsafeCurrentTask { $0?.cancel() }
      return try ReferenceMatch.fit(
        strip, frame: area, adjust: Adjust(negative: false), reference: strip.image)
    }
    await #expect(throws: CancellationError.self) { try await task.value }
  }
}
