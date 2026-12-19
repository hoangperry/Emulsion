import CoreGraphics
import Foundation

/// Keep scanner coordinates separate from the rotated, color-corrected proof.
struct PreviewSheet: Sendable {
  private let strips: [Strip]
  private let dpi: Int
  private let mount: ScanMount
  let regions: [CGRect]

  var title: String { tr("Bản xem trước", "Scanner preview") + " · \(dpi) dpi" }
  var hasUnsplitArea: Bool { strips.contains { $0.frames.count == 1 } }

  init(
    _ image: Raster, dpi: Int, mount: ScanMount, areas: [CGRect], separateFrames: Bool = true
  ) throws {
    guard [75, 150].contains(dpi), image.hasValidDimensions,
      image.pixels.count == image.width * image.height * 3,
      (1...64).contains(areas.count), areas.allSatisfy(mount.contains)
    else { throw CocoaError(.fileReadCorruptFile) }
    let unit = 25.4 / Double(dpi)
    let bed = CGRect(
      x: 0, y: 0, width: Double(image.width) * unit, height: Double(image.height) * unit
    ).intersection(CGRect(origin: .zero, size: mount.bedSize))
    var scans = [Strip]()
    var targets = [CGRect]()
    for area in areas {
      try Task.checkCancellation()
      let bounds = area.intersection(bed)
      guard mount.contains(bounds) else { throw CocoaError(.fileReadCorruptFile) }
      let crop = bounds.applying(.init(scaleX: 1 / unit, y: 1 / unit)).integral
        .intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
      var strip = try Self.readStrip(image, crop: crop, split: separateFrames)
      guard targets.count + strip.frames.count <= 64 else { throw CocoaError(.fileReadTooLarge) }
      strip.balance = try FilmBalance.measure(strip)
      scans.append(strip)
      if strip.frames.count == 1 {
        targets.append(bounds)
      } else {
        let transform = Self.scannerTransform(crop, slope: strip.deskewSlope, unit: unit)
        for frame in strip.frames {
          // Include the image edges trimmed by the detector and allow for preview quantization.
          let target = frame.rect.applying(transform).insetBy(dx: -1.2, dy: -1.2).intersection(
            bounds)
          guard mount.contains(target) else { throw CocoaError(.fileReadCorruptFile) }
          targets.append(target)
        }
      }
    }
    self.mount = mount
    self.dpi = dpi
    strips = scans
    regions = targets
  }

  private static func readStrip(_ image: Raster, crop: CGRect, split: Bool) throws -> Strip {
    let width = Int(crop.width)
    let height = Int(crop.height)
    var rgb = [UInt16]()
    rgb.reserveCapacity(width * height * 3)
    for y in Int(crop.minY)..<Int(crop.maxY) {
      try Task.checkCancellation()
      let start = 3 * (y * image.width + Int(crop.minX))
      rgb.append(contentsOf: image.pixels[start..<(start + 3 * width)])
    }
    let cropped = Raster(width: width, height: height, pixels: rgb, dpi: image.dpi)
    if split { return StripDetector.detect(cropped) }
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
    guard (0...3).contains(turns), (-3...3).contains(exposure) else {
      throw CocoaError(.fileReadCorruptFile)
    }
    var tiles = [ContactSheet.Tile]()
    for strip in strips {
      let rotation = strip.image.width < strip.image.height ? (turns + 3) % 4 : turns
      let edit = Adjust(exposure: exposure, turns: rotation, autoColor: true)
      for frame in strip.frames {
        try Task.checkCancellation()
        let raster = try ContactSheet.raster(
          strip, frame: frame, edit: edit, negative: negative, maxSide: 0)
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
