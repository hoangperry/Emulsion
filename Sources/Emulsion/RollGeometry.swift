import Foundation

/// Infer the scale from the strip itself. A credible scanner resolution also
/// handles holders that mask a few millimetres, and different X/Y resolutions.
struct RollGeometry {
  let radius: Int
  let exposure: Double
  private let pitch: Double?
  var requiresPitchCheck: Bool { pitch != nil }

  init(format: FilmFormat, width: Double, horizontal: Bool, dpi: ScanResolution?) {
    guard format != .standard else {
      // Preserve the calibrated 35 mm/half-frame crop and detection tolerances.
      radius = Int(width * 0.333)
      exposure = width
      pitch = nil
      return
    }
    var along = width / format.filmWidth
    var across = along
    if let dpi {
      let scale = (horizontal ? dpi.y : dpi.x) / 25.4
      if ((format.aperture.height - 1.5)...(format.filmWidth + 2)).contains(width / scale) {
        across = scale
        along = (horizontal ? dpi.x : dpi.y) / 25.4
      }
    }
    let breadth = format.is35mm ? width * 0.666 : min(width, across * format.aperture.height)
    radius = Int(breadth / 2)
    exposure = along * format.aperture.width
    pitch = along * format.pitch
  }

  func matches(_ rows: [Range<Int>], length: Int) -> Bool {
    guard let pitch else { return rows.contains { Double($0.count) > exposure * 0.87 } }
    // Never divide an image by aspect alone. Require an observed full exposure
    // and physical frame spacing. Only the ends may run off the scanner bed.
    func complete(_ row: Range<Int>) -> Bool {
      (0.87...1.14).contains(Double(row.count) / exposure)
    }
    guard rows.contains(where: complete) else { return false }
    for row in rows where !complete(row) {
      guard Double(row.count) < exposure,
        row.lowerBound == 0 || row.upperBound == length
      else { return false }
    }
    for (a, b) in zip(rows, rows.dropFirst()) {
      let distance = complete(a) ? b.lowerBound - a.lowerBound : b.upperBound - a.upperBound
      guard (0.87...1.14).contains(Double(distance) / pitch) else { return false }
    }
    return true
  }
}
