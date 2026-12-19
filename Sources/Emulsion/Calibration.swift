import Foundation

struct CalibrationProfile: Sendable, Codable, Equatable {
  var focus: Int
  var brightness: Int
  var notch: Int?

  // The USB backend in Scanner.capture is restricted to this model (04b8:012c).
  private static func key(_ mount: ScanMount) -> String {
    "Calibration.GT-X900.04b8-012c.v1." + mount.areaKey
  }

  private func valid(_ mount: ScanMount) -> Bool {
    (0...254).contains(focus) && (-2...0).contains(brightness)
      && (mount == .holder ? (0...4).contains(notch ?? -1) : notch == nil)
  }

  func save(mount: ScanMount, defaults: UserDefaults = .standard) throws {
    guard valid(mount) else {
      throw Scanner.Failure(tr("Thiết lập không hợp lệ.", "Invalid calibration settings."))
    }
    defaults.set(try JSONEncoder().encode(self), forKey: Self.key(mount))
  }

  static func load(mount: ScanMount, defaults: UserDefaults = .standard) -> Self? {
    guard let data = defaults.data(forKey: key(mount)), data.count < 1024,
      let profile = try? JSONDecoder().decode(Self.self, from: data), profile.valid(mount)
    else { return nil }
    return profile
  }

  static func remove(mount: ScanMount, defaults: UserDefaults = .standard) {
    defaults.removeObject(forKey: key(mount))
  }
}

enum CalibrationRun: Sendable {
  case focus, brightness

  static let dpi = 2400
  static let focusValues = [64, 76, 89, 104, 114, 124]
  static let brightnessValues = [0, -1, -2]

  static func patch(in region: CGRect, mount: ScanMount) -> CGRect? {
    guard mount.contains(region), min(region.width, region.height) >= 2 else { return nil }
    let width = min(region.width, 20)
    let height = min(region.height, 12)
    let patch = CGRect(
      x: region.minX + (region.width - width) / 2,
      y: region.minY + (region.height - height) / 2, width: width, height: height)
    return ScanArea.fits(patch, dpi: dpi, mount: mount) ? patch : nil
  }

  func passes(_ current: CalibrationProfile) -> [CalibrationProfile] {
    switch self {
    case .focus:
      Self.focusValues.map {
        CalibrationProfile(focus: $0, brightness: current.brightness, notch: current.notch)
      }
    case .brightness:
      Self.brightnessValues.map {
        CalibrationProfile(focus: current.focus, brightness: $0, notch: current.notch)
      }
    }
  }

  func suggest(_ readings: [CalibrationReading], current: Int) -> Int? {
    switch self {
    case .focus:
      return focusChoice(readings, current: current)
    case .brightness:
      guard readings.count == Self.brightnessValues.count else { return nil }
      let safe = zip(Self.brightnessValues, readings).filter {
        $1.high <= 0.001 && $1.low <= 0.001 && $1.span >= 0.02
      }
      guard let best = safe.map({ $0.1.span }).max() else { return nil }
      // Keep the current setting when the useful span is within 5% of the widest.
      let choices = safe.filter { $0.1.span >= best * 0.95 }.map { $0.0 }
      return choices.contains(current) ? current : choices.first
    }
  }

  private func focusChoice(_ readings: [CalibrationReading], current: Int) -> Int? {
    let values = Self.focusValues
    guard readings.count == values.count, let baseline = values.firstIndex(of: current),
      readings.allSatisfy({ $0.width != nil && $0.edges >= 24 && max($0.low, $0.high) < 0.05 })
    else { return nil }
    let widths = readings.compactMap(\.width)
    let ranked = widths.indices.sorted { widths[$0] < widths[$1] }
    let first = ranked[0]
    // Suppress small improvements and isolated sharp regions. The GT-X900 can
    // produce slightly different widths even with an unchanged focus command.
    guard widths[first] < widths[baseline] * 0.95, widths[first] < widths[ranked[1]] * 0.97
    else { return current }
    let wins = zip(readings[first].map, readings[baseline].map).filter { candidate, reference in
      guard let candidate, let reference else { return false }
      return candidate < reference * 0.97
    }
    return wins.count >= 5 ? values[first] : current
  }
}
