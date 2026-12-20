import CoreGraphics
import Foundation

/// Keep scanner coordinates separate from the rotated, color-corrected proof.
struct PreviewSheet: Sendable {
  private let strips: [Strip]
  private let dpi: Int
  private let mount: ScanMount
  private let fullBorder: Bool
  private let format: FilmFormat
  let regions: [CGRect]
  let truncated: Set<Int>

  var title: String { tr("Bản xem trước", "Scanner preview") + " · \(dpi) dpi" }
  var hasUnsplitArea: Bool { !format.isSheet && strips.contains { $0.frames.count == 1 } }
  var stripIndices: [Int] {
    strips.indices.flatMap { Array(repeating: $0, count: strips[$0].frames.count) }
  }

  init(
    _ image: Raster, dpi: Int, mount: ScanMount, areas: [CGRect], separateFrames: Bool = true,
    fullBorder: Bool = false, format: FilmFormat = .standard
  ) throws {
    guard format.supports(mount) else { throw CocoaError(.fileReadCorruptFile) }
    let fullBorder = fullBorder && format.is35mm
    try Self.validate(image, dpi: dpi, mount: mount, areas: areas, fullBorder: fullBorder)
    let unit = 25.4 / Double(dpi)
    let bed = Self.previewBed(image, unit: unit, mount: mount)
    var scans = [Strip]()
    var targets = [CGRect]()
    var clipped = Set<Int>()
    for area in areas {
      try Task.checkCancellation()
      let bounds = area.intersection(bed)
      guard mount.contains(bounds) else { throw CocoaError(.fileReadCorruptFile) }
      let crop = bounds.applying(.init(scaleX: 1 / unit, y: 1 / unit)).integral
        .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
      var strip = try Self.readStrip(
        image, crop: crop, split: separateFrames, format: format, dpi: dpi)
      guard targets.count + strip.frames.count <= 64 else { throw CocoaError(.fileReadTooLarge) }
      let transform = Self.scannerTransform(crop, slope: strip.deskewSlope, unit: unit)
      if fullBorder {
        // The projected apertures set both strip balance and local exposure.
        // The TIFF targets also include both real rows of perforations.
        let single = strip.frames.count == 1
        let samples = try strip.frames.indices.map { index in
          let scan =
            single
            ? FullBorderScan(bounds, mount: mount, bed: bed)
            : FullBorderScan(strip: strip, index: index, transform: transform, unit: unit, bed: bed)
          guard let scan, mount.contains(scan.area) else { throw CocoaError(.fileReadCorruptFile) }
          if scan.truncated { clipped.insert(targets.count) }
          targets.append(scan.area)
          let interior = Self.samplingRect(
            strip.frames[index].rect, transform: transform, unit: unit, single: single)
          return Frame(rect: interior, partial: scan.truncated)
        }
        strip = Strip(image: image, frames: samples)
      } else {
        let areas = try Self.scanTargets(
          strip.frames, bounds: bounds, transform: transform, mount: mount)
        targets.append(contentsOf: areas)
      }
      strip.balance = try FilmBalance.measure(strip)
      scans.append(strip)
    }
    self.mount = mount
    self.dpi = dpi
    self.fullBorder = fullBorder
    self.format = format
    strips = scans
    regions = targets
    truncated = clipped
  }

  private static func scanTargets(
    _ frames: [Frame], bounds: CGRect, transform: CGAffineTransform, mount: ScanMount
  ) throws -> [CGRect] {
    if frames.count == 1 { return [bounds] }
    return try frames.map { frame in
      // Include the image edges trimmed by the detector and allow for preview quantization.
      let target = frame.rect.applying(transform).insetBy(dx: -1.2, dy: -1.2).intersection(bounds)
      guard mount.contains(target) else { throw CocoaError(.fileReadCorruptFile) }
      return target
    }
  }

  private static func previewBed(_ image: Raster, unit: Double, mount: ScanMount) -> CGRect {
    CGRect(x: 0, y: 0, width: Double(image.width) * unit, height: Double(image.height) * unit)
      .intersection(CGRect(origin: .zero, size: mount.bedSize))
  }

  private static func validate(
    _ image: Raster, dpi: Int, mount: ScanMount, areas: [CGRect], fullBorder: Bool
  ) throws {
    if fullBorder && mount == .holder { throw Scanner.Failure(FullBorderScan.holderHint) }
    guard [75, 150].contains(dpi), image.hasValidDimensions,
      image.pixels.count == image.width * image.height * 3,
      (1...64).contains(areas.count), areas.allSatisfy(mount.contains)
    else { throw CocoaError(.fileReadCorruptFile) }
  }

  private static func samplingRect(
    _ rect: CGRect, transform: CGAffineTransform, unit: CGFloat, single: Bool
  ) -> CGRect {
    let box = rect.applying(transform).applying(.init(scaleX: 1 / unit, y: 1 / unit))
    if single {
      return box.insetBy(dx: floor(box.width * 0.22), dy: floor(box.height * 0.22))
    }
    // Fit an axis-aligned sample inside the tilted exposure. An outer bounding
    // box would include film markings and the gaps between adjacent photos.
    let scale = min(rect.width / box.width, rect.height / box.height)
    return box.insetBy(
      dx: (box.width - rect.width * scale) / 2, dy: (box.height - rect.height * scale) / 2)
  }

  private static func readStrip(
    _ image: Raster, crop: CGRect, split: Bool, format: FilmFormat, dpi: Int
  ) throws -> Strip {
    let width = Int(crop.width)
    let height = Int(crop.height)
    var rgb = [UInt16]()
    rgb.reserveCapacity(width * height * 3)
    for y in Int(crop.minY)..<Int(crop.maxY) {
      try Task.checkCancellation()
      let start = 3 * (y * image.width + Int(crop.minX))
      rgb.append(contentsOf: image.pixels[start..<(start + 3 * width)])
    }
    let resolution = ScanResolution(x: Double(dpi), y: Double(dpi))
    let cropped = Raster(width: width, height: height, pixels: rgb, dpi: resolution)
    if split { return StripDetector.detect(cropped, format: format) }
    return Strip(image: cropped, frames: [Frame(rect: CGRect(origin: .zero, size: crop.size))])
  }

  // This is the sampling transform from StripDetector.rotate, expressed at pixel
  // boundaries instead of pixel centers, then translated back to the scanner bed.
  private static func scannerTransform(_ crop: CGRect, slope: Double, unit: Double)
    -> CGAffineTransform
  {
    let cosine = unit / sqrt(1 + slope * slope)
    let sine = slope * cosine
    return CGAffineTransform(
      a: cosine, b: -sine, c: sine, d: cosine,
      tx: crop.midX * unit - (cosine * crop.width + sine * crop.height) / 2,
      ty: crop.midY * unit - (cosine * crop.height - sine * crop.width) / 2)
  }

  func scanAreas(for selection: Set<Int>, dpi: Int) -> [CGRect] {
    guard [600, 1200, 2400, 3200].contains(dpi),
      selection.allSatisfy(regions.indices.contains)
    else { return [] }
    let result = selection.sorted().map { regions[$0] }
    return result.allSatisfy { ScanArea.fits($0, dpi: dpi, mount: mount) } ? result : []
  }

  func contactSheet(negative: Bool, exposure: Double = 0, turns: Int = 0) throws -> ContactSheet {
    guard turns == 0 || turns == 2, (-3...3).contains(exposure) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var tiles = [ContactSheet.Tile]()
    for strip in strips {
      let edit = Adjust(exposure: exposure, turns: turns, autoColor: true)
      for aperture in strip.frames {
        try Task.checkCancellation()
        var frame = aperture
        if fullBorder {
          let scale = Double(dpi) / 25.4
          frame.rect = regions[tiles.count].applying(.init(scaleX: scale, y: scale))
        }
        let raster: Raster
        if fullBorder && !negative {
          raster = try ColorEngine.render(
            strip, frame: frame, adjust: edit, maxSide: 0, sampleArea: aperture.rect)
        } else {
          raster = try ContactSheet.raster(
            strip, frame: frame, edit: edit, negative: negative, maxSide: 0)
        }
        tiles.append(
          ContactSheet.Tile(
            image: try RasterIO.cgImage(raster), number: tiles.count + 1, partial: frame.partial,
            simulated: false, dimensions: CGSize(width: raster.width, height: raster.height)))
      }
    }
    return try ContactSheet(preview: tiles, negative: negative)
  }
}

extension ContactSheet {
  fileprivate init(preview: [Tile], negative: Bool) throws {
    tiles = preview
    layout = try ContactSheetLayout(
      aspects: preview.map { $0.dimensions.width / $0.dimensions.height })
    self.negative = negative
    base = nil
    scannedEdges = false
    fullRoll = false
  }
}
