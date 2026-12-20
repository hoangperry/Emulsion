import Foundation
import Vision

enum EdgeFormat: String, Codable, Sendable, CaseIterable {
  case full, half, panoramic

  var title: String {
    switch self {
    case .full: "35 mm · 36 × 24"
    case .half: tr("Nửa khung · 18 × 24", "Half frame · 18 × 24")
    case .panoramic: tr("Toàn cảnh", "Panoramic")
    }
  }

  static func infer(ratio: Double) -> Self? {
    switch ratio {
    case 0.60...0.92: .half
    case 1.28...1.75: .full
    case 2.0...3.5: .panoramic
    default: nil
    }
  }
}

struct EdgeBand {
  let pixels: [UInt8]
  let width: Int
  let height: Int
  let step: Int
  let horizontal: Bool

  init?(_ strip: Strip, side: Int) {
    let image = strip.image
    guard let area = strip.frames.first?.rect else { return nil }
    let single =
      strip.frames.count == 1 && strip.singleHorizontal != nil
      && strip.singleBorder != nil
    let along = single ? strip.singleHorizontal == true : image.width > image.height
    let border = single ? strip.singleBorder : nil
    let diameter =
      border.map { along ? $0.height : $0.width }
      ?? (along ? area.height : area.width) / 0.666
    let center =
      border.map { along ? $0.midY : $0.midX }
      ?? (along ? area.midY : area.midX)
    let outer = Int(center - CGFloat(side) * floor(diameter / 2)) - (side == 1 ? 0 : 1)
    let spacing = max(1, Int((diameter / 1650).rounded()))
    let w = (along ? image.width : image.height) / spacing
    let h = Int(diameter * 0.06) / spacing
    let end = outer + side * (h - 1) * spacing
    let cross = along ? image.height : image.width
    guard h >= 16, min(outer, end) >= 0, max(outer, end) < cross,
      w > h, w <= 8_000_000 / h
    else { return nil }
    func green(_ x: Int, _ y: Int) -> Int {
      let u = outer + side * y * spacing
      let v = x * spacing
      return Int(image.pixels[3 * (along ? u * image.width + v : v * image.width + u) + 1])
    }
    // Normalize the lettering against the film's own clear base. Perforations
    // and uncovered scanner glass may be far brighter than either.
    let sample = stride(from: 0, to: w, by: max(1, w / 2000)).flatMap { x in
      [green(x, h / 4), green(x, h / 2), green(x, 3 * h / 4)]
    }.sorted()
    let low = sample[sample.count / 25]
    let high = sample[sample.count * 7 / 10]
    let span = max(512, high - low)
    var values = [UInt8]()
    values.reserveCapacity(w * h)
    for y in 0..<h {
      if Task.isCancelled { return nil }
      for x in 0..<w {
        values.append(UInt8(clamping: (green(x, y) - low) * 255 / span))
      }
    }
    pixels = values
    width = w
    height = h
    step = spacing
    horizontal = along
  }

  func crop(_ rect: CGRect, reversed: Bool) throws -> CGImage {
    let start = max(0, Int(horizontal ? rect.minX : rect.minY) / step)
    let stop = min(width, Int(horizontal ? rect.maxX : rect.maxY) / step)
    let w = stop - start
    let pad = height / 3
    let h = height + 2 * pad
    guard w > 0 else { throw CocoaError(.fileReadCorruptFile) }
    var data = [UInt8](repeating: 255, count: w * h)
    for y in (height / 16)..<height {
      for x in 0..<w {
        let u = reversed ? stop - 1 - x : start + x
        data[(y + pad) * w + x] = pixels[y * width + u]
      }
    }
    guard let provider = CGDataProvider(data: Data(data) as CFData),
      let image = CGImage(
        width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [], provider: provider, decode: nil,
        shouldInterpolate: false, intent: .defaultIntent)
    else { throw CocoaError(.fileReadCorruptFile) }
    return image
  }
}

enum EdgeReader {
  struct TextHit {
    let text: String
    let confidence: Float
    let frame: Int
    let reversed: Bool
    var image: CGImage?
  }

  static func tick(_ value: String) -> Int? {
    let text = value.uppercased()
    let suffix = text.hasSuffix("A")
    let digits = text.dropLast(suffix ? 1 : 0)
    guard (1...2).contains(digits.count), digits != "00",
      digits.allSatisfy({ $0.isASCII && $0.isNumber }),
      let number = Int(digits), number <= 61
    else { return nil }
    return 2 * number + (suffix ? 1 : 0)
  }

  static func read(_ strip: Strip) throws -> EdgeReading? {
    try Task.checkCancellation()
    let frames = strip.frames
    let image = strip.image
    let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let reference = frames.firstIndex(where: { !$0.partial }) ?? 0
    let single =
      frames.count == 1 && strip.singleHorizontal != nil
      && strip.singleBorder.map { !$0.isEmpty && bounds.contains($0) } == true
    guard image.hasValidDimensions, single || (2...64).contains(frames.count),
      frames.allSatisfy({ !$0.rect.isEmpty && bounds.contains($0.rect) }),
      single
        || ScannedFilm.available(
          strip: strip, frames: frames, edits: frames.map { _ in Adjust() }, indices: [reference]),
      let a = EdgeBand(strip, side: 1), let b = EdgeBand(strip, side: -1)
    else { return nil }
    let left = a.barcodes()
    let right = b.barcodes()
    let marks = left.count >= right.count ? left : right
    let bands = !marks.isEmpty ? [left.count >= right.count ? b : a] : [a, b]
    let directions = marks.first.map { [$0.reversed] } ?? [false, true]
    var hits = [TextHit]()
    var failures = 0
    var fallback = false
    for band in bands {
      for reversed in directions {
        for i in frames.indices.prefix(8) where failures < 2 {
          try Task.checkCancellation()
          let image = try band.crop(frames[i].rect, reversed: reversed)
          do {
            hits += try withFallback(using: &fallback) { useBackup in
              try recognize(image, index: i, reversed: reversed, backup: useBackup)
            }
          } catch {
            // An unavailable Vision model must not discard the DX track
            // or earlier successful reads. Avoid retrying every exposure.
            failures += 1
          }
        }
      }
    }
    try Task.checkCancellation()
    return try EdgeReading(
      frames: frames, band: bands[0], marks: marks, hits: hits, visionFailed: failures > 0)
  }

  // If the system model cannot start, use the previous local model for this strip.
  static func withFallback(
    using backup: inout Bool, _ attempt: (Bool) throws -> [TextHit]
  ) throws -> [TextHit] {
    if backup { return try attempt(true) }
    do {
      return try attempt(false)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      try Task.checkCancellation()
      backup = true
      return try attempt(true)
    }
  }

  private static func recognize(
    _ image: CGImage, index: Int, reversed: Bool, backup: Bool
  ) throws -> [TextHit] {
    var hits = [TextHit]()
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    request.recognitionLevel = .accurate
    if backup {
      request.revision = VNRecognizeTextRequestRevision2
    }
    try VNImageRequestHandler(cgImage: image).perform([request])
    for observation in request.results ?? [] {
      guard let result = observation.topCandidates(1).first, result.confidence >= 0.5 else {
        continue
      }
      let value = result.string.uppercased().split(whereSeparator: \.isWhitespace)
        .joined(separator: " ")
      guard !value.isEmpty, value.count <= 40 else { continue }
      hits.append(
        TextHit(
          text: value, confidence: result.confidence, frame: index, reversed: reversed, image: image
        ))
    }
    return hits
  }
}
