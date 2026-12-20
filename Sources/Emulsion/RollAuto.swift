import Foundation

/// Compact measurements of the ungraded negative. The two median passes give
/// each photograph on a strip and each strip in a roll one vote, regardless of DPI.
struct RollSample: Sendable, Equatable {
  let levels: [[Double]]
  let frames: Int

  static func measure(
    _ strip: Strip, frames: [Frame], edits: [Adjust], included: [Bool]
  ) throws -> Self? {
    guard strip.image.hasValidDimensions, frames.count == edits.count,
      frames.count == included.count, frames.count <= 64
    else { throw CocoaError(.fileReadCorruptFile) }
    var readings = [[[Double]]]()
    for i in frames.indices where included[i] {
      try Task.checkCancellation()
      let frame = frames[i]
      let edit = edits[i]
      guard !frame.partial, edit.negative, !edit.monochrome else { continue }
      // Trust a verified aperture. Where the detector cannot establish both
      // edges, use the inset picture even if border display is switched off.
      let area = FilmBorder(strip, frame: frame, edit: Adjust(fullBorder: true)).sample
      var samples = [[Double]](repeating: [], count: 3)
      try FilmBalance.eachPixel(strip.image, area: area, budget: 8192) { pixel in
        guard pixel.max() < 65535 else { return }
        for channel in 0..<3 { samples[channel].append(pixel[channel]) }
      }
      guard samples[0].count >= 64 else { continue }
      let levels = samples.map { FilmBalance.landmarks($0.sorted(), tail: 0.005) }
      // A blank rebate or a nearly flat exposure has no reliable dye contrast.
      guard levels.allSatisfy({ $0[0] > 1.08 * $0[8] }) else { continue }
      readings.append(levels)
    }
    guard !readings.isEmpty else { return nil }
    return Self(levels: median(readings), frames: readings.count)
  }

  // The midpoint of two optical densities is the geometric mean of their samples.
  static func median(_ readings: [[[Double]]]) -> [[Double]] {
    (0..<3).map { channel in
      (0..<9).map { position in
        let sorted = readings.map { $0[channel][position] }.sorted()
        return sqrt(sorted[(sorted.count - 1) / 2] * sorted[sorted.count / 2])
      }
    }
  }
}

enum RollCapture: String, Codable, Sendable {
  case scanner, camera, raw

  static func identify(_ url: URL?, cameraNegative: Bool) -> Self? {
    guard let url else { return nil }
    if CameraImport.isRaw(url) { return .raw }
    if cameraNegative { return .camera }
    return ["tif", "tiff"].contains(url.pathExtension.lowercased()) ? .scanner : nil
  }
}

struct RollBalance: Codable, Sendable, Equatable {
  let roll: UUID
  let capture: RollCapture
  let format: FilmFormat
  let stock: String
  let dxCode: String?
  let strips: Int
  let frames: Int
  let levels: [[Double]]

  var isValid: Bool {
    guard (2...4096).contains(strips), (strips...(strips * 64)).contains(frames),
      stock.utf8.count <= 320, stock.count <= 80, stock == Self.normalized(stock),
      stock.rangeOfCharacter(from: .controlCharacters) == nil, FilmLabel(dxCode: dxCode).isValid,
      levels.count == 3
    else { return false }
    return levels.allSatisfy { channel in
      channel.count == 9 && channel.allSatisfy { (8...65535).contains($0) }
        && zip(channel, channel.dropFirst()).allSatisfy { $0 >= $1 }
        && channel[0] > channel[8]
    }
  }

  static func normalized(_ stock: String) -> String {
    stock.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
  }

  static var mismatch: Scanner.Failure {
    Scanner.Failure(
      tr(
        "Kiểm tra cuộn, loại phim, mã DX, khổ phim và nguồn ảnh trước khi cân màu.",
        "Check the roll, film stock, DX code, format and capture type before balancing."))
  }

  static func validate(
    _ edits: [Adjust], source: URL?, cameraNegative: Bool, format: FilmFormat, label: FilmLabel
  ) throws {
    for profile in edits.compactMap(\.rollBalance) {
      guard profile.isValid,
        profile.capture == RollCapture.identify(source, cameraNegative: cameraNegative),
        profile.format == format, profile.accepts(label)
      else { throw mismatch }
    }
  }

  func accepts(_ label: FilmLabel) -> Bool {
    let known = Self.normalized(label.stock)
    return (known.isEmpty || stock.isEmpty || stock == known)
      && (dxCode == nil || label.dxCode == nil || dxCode == label.dxCode)
  }

  static func fit(
    _ samples: [RollSample?], roll: UUID, capture: RollCapture, format: FilmFormat,
    label: FilmLabel
  ) throws -> Self {
    let valid = samples.compactMap { $0 }
    guard valid.count >= 2 else {
      throw Scanner.Failure(
        tr(
          "Chọn khung âm bản màu nguyên vẹn và đủ tương phản trên ít nhất hai dải đã lưu cùng cuộn.",
          "Check complete, non-flat color negatives on at least two saved strips of the same roll.")
      )
    }
    let balance = Self(
      roll: roll, capture: capture, format: format, stock: normalized(label.stock),
      dxCode: label.dxCode,
      strips: valid.count, frames: valid.reduce(0) { $0 + $1.frames },
      levels: RollSample.median(valid.map(\.levels)))
    guard balance.isValid else { throw mismatch }
    return balance
  }
}
