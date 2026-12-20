import Foundation

/// Sampling stays inside the picture. Expansion is only for display and export.
struct FilmBorder: Sendable {
  let output: CGRect
  let sample: CGRect
  let verified: Bool
  let isolateBalance: Bool

  init(_ strip: Strip, frame: Frame, edit: Adjust) {
    let bounds = CGRect(x: 0, y: 0, width: strip.image.width, height: strip.image.height)
    let crop = frame.rect.integral.intersection(bounds)
    guard edit.fullBorder == true, !crop.isEmpty else {
      output = crop
      sample = crop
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
      verified = true
      isolateBalance = false
    } else {
      // A partial scan can have only one row, or a dark mount. Retain every
      // pixel of the crop but keep any open perforations out of both fits.
      output = crop
      sample = crop.insetBy(dx: floor(crop.width * 0.22), dy: floor(crop.height * 0.22))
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
