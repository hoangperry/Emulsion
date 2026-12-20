import Foundation

/// Sampling stays inside the picture. Expansion is only for display and export.
struct FilmBorder: Sendable {
  let output: CGRect
  let sample: CGRect
  let aperture: CGRect?
  let verified: Bool
  let isolateBalance: Bool

  init(_ strip: Strip, frame: Frame, edit: Adjust) {
    let bounds = CGRect(x: 0, y: 0, width: strip.image.width, height: strip.image.height)
    let crop = frame.rect.integral.intersection(bounds)
    guard edit.fullBorder == true, !crop.isEmpty else {
      output = crop
      sample = crop
      aperture = nil
      verified = false
      isolateBalance = false
      return
    }
    let center = CGPoint(x: crop.midX, y: crop.midY)
    if let aperture = strip.frames.first(where: { $0.rect.contains(center) }),
      let box = ScannedFilm(strip: strip, frames: [frame], edits: [Adjust()], indices: [0])?
        .exposures.first?.rect
    {
      output = box.integral.intersection(bounds)
      sample = aperture.rect.integral.intersection(crop)
      self.aperture = aperture.rect.integral
      verified = true
      isolateBalance = false
    } else {
      // A partial scan can have only one row, or a dark mount. Retain every
      // pixel of the crop but keep any open perforations out of both fits.
      output = crop
      sample = crop.insetBy(dx: floor(crop.width * 0.22), dy: floor(crop.height * 0.22))
      aperture = nil
      verified = false
      isolateBalance = true
    }
  }

  /// Align the histogram with the rendered image, including print orientation.
  func histogramArea(in image: Raster, edit: Adjust) -> CGRect? {
    guard output != sample, !output.isEmpty, !sample.isEmpty else { return nil }
    var rect = CGRect(
      x: (sample.minX - output.minX) / output.width,
      y: (sample.minY - output.minY) / output.height,
      width: sample.width / output.width, height: sample.height / output.height)
    for _ in 0..<((edit.turns + 4) % 4) {
      rect = CGRect(x: 1 - rect.maxY, y: rect.minX, width: rect.height, height: rect.width)
    }
    if edit.mirrored { rect.origin.x = 1 - rect.maxX }
    return rect.applying(.init(scaleX: CGFloat(image.width), y: CGFloat(image.height)))
  }
}

/// Let light through clear stock openings on positive prints. Work in scanner
/// coordinates before rotation, independent of the edited crop or print grade.
struct FilmOpenings {
  private let horizontal: Bool
  private let picture: Range<Int>

  init?(_ strip: Strip, border: FilmBorder, preview: CGRect?) {
    guard let aperture = preview ?? border.aperture else { return nil }
    let area = border.output
    if preview != nil {
      horizontal = aperture.height / area.height < aperture.width / area.width
    } else {
      horizontal = strip.singleHorizontal ?? (strip.image.width > strip.image.height)
    }
    picture =
      horizontal
      ? Int(aperture.minY)..<Int(aperture.maxY)
      : Int(aperture.minX)..<Int(aperture.maxX)
  }

  func isRail(_ x: Int, _ y: Int) -> Bool {
    !picture.contains(horizontal ? y : x)
  }

  // The orange mask can clip red. Both remaining channels must transmit
  // light, with a soft transition across the scanner's blurred hole edges.
  static func light(_ image: Raster, at i: Int) -> Double {
    let clear = min(image.pixels[i + 1], image.pixels[i + 2])
    let t = min(1, max(0, (Double(clear) - 42500) / 8500))
    return t * t * (3 - 2 * t)
  }
}

extension Strip {
  func outputRect(_ frame: Frame, edit: Adjust) -> CGRect {
    edit.fullBorder == true
      ? FilmBorder(self, frame: frame, edit: edit).output : frame.rect.integral
  }
}

extension Studio {
  func syncBorders(_ enabled: Bool, indices: [Int]) async throws {
    guard let strip, frames.count == edits.count, edits.count == thumbs.count,
      indices.allSatisfy(edits.indices.contains)
    else { throw CocoaError(.fileReadCorruptFile) }
    let original = edits
    let session = id
    let regions = frames.map(\.rect)
    let affected = indices.filter { (original[$0].fullBorder == true) != enabled }
    guard !affected.isEmpty else { return }
    let changed = affected.map { i in
      var value = original[i]
      value.fullBorder = enabled ? true : nil
      return value
    }
    let images = try await RenderPool.thumbnails(
      strip, frames: affected.map { frames[$0] }, edits: changed)
    try Task.checkCancellation()
    guard id == session, edits == original, frames.map(\.rect) == regions else {
      throw CancellationError()
    }
    for (offset, i) in affected.enumerated() {
      edits[i] = changed[offset]
      thumbs[i] = images[offset]
    }
    resetComparison()
  }
}
