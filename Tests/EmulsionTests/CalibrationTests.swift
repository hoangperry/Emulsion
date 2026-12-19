import Foundation
import Testing

@testable import Emulsion

struct CalibrationTests {
  @Test func focusIsExplicitAndBoundedBeforeScanning() throws {
    for focus in [0, 64, 76, 89, 104, 114, 124, 254] {
      let args = try Scanner.arguments(dpi: 2400, rect: nil, mount: .holder, focus: focus)
      let index = try #require(args.firstIndex(of: "--focus"))
      #expect(args[index + 1] == String(focus))
    }
    for focus in [-1, 255, Int.max] {
      #expect(throws: Scanner.Failure.self) {
        try Scanner.arguments(dpi: 2400, rect: nil, focus: focus)
      }
    }
  }

  @Test func patchStaysInsideChosenRegionAndBed() throws {
    let region = CGRect(x: 12, y: 11, width: 36, height: 110)
    let patch = try #require(CalibrationRun.patch(in: region, mount: .holder))
    #expect(patch == CGRect(x: 20, y: 60, width: 20, height: 12))
    #expect(CalibrationRun.patch(in: patch, mount: .anr) == patch)
    for area in [
      CGRect.zero, .infinite, region.offsetBy(dx: 140, dy: 0),
      CGRect(x: 20, y: 20, width: 1, height: 10),
    ] {
      #expect(CalibrationRun.patch(in: area, mount: .anr) == nil)
    }
    let settings = CalibrationProfile(focus: 89, brightness: -1, notch: 3)
    #expect(CalibrationRun.focus.passes(settings).map(\.focus) == [64, 76, 89, 104, 114, 124])
    #expect(CalibrationRun.focus.passes(settings).allSatisfy { $0.brightness == -1 })
    #expect(CalibrationRun.brightness.passes(settings).map(\.brightness) == [0, -1, -2])
    #expect(CalibrationRun.brightness.passes(settings).allSatisfy { $0.focus == 89 })
  }

  @Test func profilesAreValidatedAndIsolatedByMount() throws {
    let name = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let holder = CalibrationProfile(focus: 114, brightness: -2, notch: 4)
    try holder.save(mount: .holder, defaults: defaults)
    #expect(CalibrationProfile.load(mount: .holder, defaults: defaults) == holder)
    #expect(CalibrationProfile.load(mount: .anr, defaults: defaults) == nil)
    #expect(CalibrationProfile.load(mount: .glass, defaults: defaults) == nil)
    for invalid in [
      CalibrationProfile(focus: 255, brightness: -1, notch: 1),
      CalibrationProfile(focus: 64, brightness: -3, notch: 2),
      CalibrationProfile(focus: 64, brightness: 0, notch: 5),
    ] {
      #expect(throws: Scanner.Failure.self) {
        try invalid.save(mount: .holder, defaults: defaults)
      }
    }
    #expect(CalibrationProfile.load(mount: .holder, defaults: defaults) == holder)
    CalibrationProfile.remove(mount: .holder, defaults: defaults)
    #expect(CalibrationProfile.load(mount: .holder, defaults: defaults) == nil)
  }

  private func chart(soft: Bool = false, uneven: Bool = false) -> Raster {
    let side = 600
    var pixels: [UInt16] = []
    for _ in 0..<side {
      for x in 0..<side {
        let ramp = soft || (uneven && x < 200) ? 14 : 3
        let distance = abs((x % 64) - 32) - 16
        let value = UInt16(max(8000, min(50000, 29000 + distance * 42000 / ramp)))
        pixels.append(contentsOf: [value, value, value])
      }
    }
    return Raster(width: side, height: side, pixels: pixels)
  }

  @Test func measuresLocalEdgesAndFlagsUnevenSharpness() throws {
    let sharp = try CalibrationReading.measure(chart())
    let soft = try CalibrationReading.measure(chart(soft: true))
    let uneven = try CalibrationReading.measure(chart(uneven: true))
    #expect(try #require(sharp.width) < #require(soft.width) * 0.5)
    #expect(sharp.map.compactMap { $0 }.count == 9)
    #expect(!sharp.uneven && !sharp.rings)
    #expect(uneven.uneven)
    #expect(try #require(uneven.map[0]) > #require(uneven.map[2]))
    let readings = [soft, soft, soft, sharp, soft, soft]
    #expect(CalibrationRun.focus.suggest(readings, current: 89) == 104)
    #expect(CalibrationRun.focus.suggest(Array(readings.prefix(4)), current: 89) == nil)
    #expect(CalibrationRun.focus.suggest(Array(repeating: sharp, count: 6), current: 89) == 89)
  }

  @Test func detectsRadialFringesAndRejectsFlatImages() throws {
    let side = 240
    var pixels: [UInt16] = []
    for y in 0..<side {
      for x in 0..<side {
        let radius = hypot(Double(x - side / 2), Double(y - side / 2))
        let wave = Int(2400 * sin(radius * 0.38))
        pixels.append(contentsOf: [UInt16(30000 + wave), 22000, UInt16(18000 - wave)])
      }
    }
    let rings = Raster(width: side, height: side, pixels: pixels)
    #expect(try CalibrationReading.measure(rings).rings)
    let flat = try CalibrationReading.measure(
      Raster(width: side, height: side, pixels: Array(repeating: 20000, count: side * side * 3)))
    #expect(flat.width == nil && !flat.uneven && !flat.rings)
    #expect(CalibrationRun.focus.suggest(Array(repeating: flat, count: 6), current: 89) == nil)
    #expect(throws: (any Error).self) {
      try CalibrationReading.measure(Raster(width: 10, height: 100, pixels: [1, 2, 3]))
    }
  }

  @Test func detectsBothClippingEndsAndKeepsShadowDetail() throws {
    func reading(_ limit: UInt16?) throws -> CalibrationReading {
      let values = (0..<10000).flatMap { i -> [UInt16] in
        let value = UInt16(2000 + 5 * i)
        return [i < 1000 ? limit ?? value : value, value, value]
      }
      return try CalibrationReading.measure(Raster(width: 100, height: 100, pixels: values))
    }
    let clipped = try reading(65535)
    let safe = try reading(nil)
    let dark = try reading(0)
    #expect(clipped.high == 0.1 && clipped.low == 0)
    #expect(dark.low == 0.1 && dark.high == 0)
    #expect((0.70...0.80).contains(safe.span))
    #expect(CalibrationRun.brightness.suggest([clipped, safe, dark], current: 0) == -1)
    #expect(CalibrationRun.brightness.suggest([clipped, dark, dark], current: 0) == nil)
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["EMULSION_CALIBRATION_DIR"] != nil))
  func realScannerPatchesSeparateOpticalPathsButNotRepeatedCaptures() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EMULSION_CALIBRATION_DIR"])
    let root = URL(fileURLWithPath: path)
    func edge(_ name: String, _ focus: Int) throws -> Double {
      let file = root.appendingPathComponent(name)
      let log = try String(contentsOf: file.appendingPathExtension("log"), encoding: .utf8)
      #expect(log.contains("setting focus to \(focus)"))
      let scan = try RasterIO.read(file.appendingPathExtension("tif"))
      let reading = try CalibrationReading.measure(scan)
      #expect(reading.map.compactMap { $0 }.count >= 5)
      return try #require(reading.width)
    }
    let glass = try edge("glass-64", 64)
    let repeatGlass = try edge("glass-64-repeat", 64)
    let narrow = try edge("tu-89", 89)
    #expect(abs(repeatGlass / glass - 1) < 0.08)
    #expect(narrow < glass * 0.9)
  }
}
