import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ContactSheetLayout: Sendable {
  static let width: CGFloat = 3600
  static let margin: CGFloat = 150
  let height: Int
  let boxes: [CGRect]
  let slots: [CGRect]

  // Justify each row by its photographs' actual proportions. Reserve enough space
  // for the frame number even when the crop is an exceptionally thin sliver.
  init(aspects: [CGFloat]) throws {
    guard (1...64).contains(aspects.count), aspects.allSatisfy({ $0.isFinite && $0 > 0 })
    else { throw CocoaError(.fileReadCorruptFile) }
    let ratios = aspects.map { min(2, max(0.6, $0)) }
    let ideal = Int((sqrt(ratios.reduce(0, +)) * 0.86).rounded())
    let rows = max(1, min(ideal, aspects.count / 2))
    let rowGap: CGFloat = 125
    let gutter: CGFloat = 52
    let top: CGFloat = 414
    let bottom: CGFloat = 174
    let limit = (4800 - top - bottom) / CGFloat(rows) - rowGap
    var cells: [CGRect] = []
    var photos: [CGRect] = []
    var y = top
    for remaining in (1...rows).reversed() {
      let columns = (aspects.count - cells.count + remaining - 1) / remaining
      let indices = cells.count..<(cells.count + columns)
      let available = Self.width - 2 * Self.margin - CGFloat(columns - 1) * gutter
      let total = ratios[indices].reduce(0, +)
      let h = min(limit, available / total)
      var x = Self.margin + (available - total * h) / 2
      for i in indices {
        let cell = CGRect(x: x, y: y, width: ratios[i] * h, height: h)
        let w = min(cell.width, h * aspects[i])
        let photoHeight = min(h, cell.width / aspects[i])
        cells.append(cell)
        photos.append(
          CGRect(
            x: cell.midX - w / 2, y: cell.midY - photoHeight / 2, width: w, height: photoHeight))
        x = cell.maxX + gutter
      }
      y += h + rowGap
    }
    slots = cells
    boxes = photos
    height = Int((y + bottom).rounded())
  }
}

struct ContactSheet: Sendable {
  struct Tile: Sendable {
    let image: CGImage
    let number: Int
    let partial: Bool
    let simulated: Bool
    let dimensions: CGSize
  }

  let tiles: [Tile]
  let layout: ContactSheetLayout
  let negative: Bool

  init(strip: Strip, frames: [Frame], edits: [Adjust], indices: [Int], negative: Bool) throws {
    guard (1...64).contains(indices.count), frames.count == edits.count,
      indices.allSatisfy(frames.indices.contains), Set(indices).count == indices.count
    else { throw CocoaError(.fileReadCorruptFile) }
    let bounds = CGRect(x: 0, y: 0, width: strip.image.width, height: strip.image.height)
    let sizes = try indices.map { i -> CGSize in
      let crop = frames[i].rect
      guard !crop.isEmpty, bounds.contains(crop), edits[i].isValid else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let size = crop.integral.size
      return edits[i].turns.isMultiple(of: 2)
        ? size : CGSize(width: size.height, height: size.width)
    }
    let grid = try ContactSheetLayout(aspects: sizes.map { $0.width / $0.height })
    tiles = try indices.enumerated().map { offset, i in
      try Task.checkCancellation()
      let photo = grid.boxes[offset]
      let size = Int(ceil(max(photo.width, photo.height)))
      let raster = try Self.raster(
        strip, frame: frames[i], edit: edits[i], negative: negative, maxSide: size)
      return Tile(
        image: try RasterIO.cgImage(raster), number: i + 1, partial: frames[i].partial,
        simulated: negative && !edits[i].negative, dimensions: sizes[offset])
    }
    layout = grid
    self.negative = negative
  }

  static func raster(
    _ strip: Strip, frame: Frame, edit: Adjust, negative: Bool, maxSide: Int
  ) throws -> Raster {
    // Keep the scanner's film mask intact. Only an imported positive needs a simulated negative.
    let source = Adjust(turns: edit.turns, mirrored: edit.mirrored, negative: false)
    let image = try ColorEngine.render(
      strip, frame: frame, adjust: negative && edit.negative ? source : edit, maxSide: maxSide)
    guard negative && !edit.negative else { return image }
    return Raster(
      width: image.width, height: image.height, pixels: image.pixels.map { UInt16.max - $0 })
  }

  static func write(_ page: CGImage, to url: URL) throws {
    guard url.isFileURL, ["jpg", "jpeg"].contains(url.pathExtension.lowercased()) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    let data = NSMutableData()
    guard
      let output = CGImageDestinationCreateWithData(
        data, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    let options =
      [
        kCGImageDestinationLossyCompressionQuality: 0.96,
        kCGImagePropertyDPIWidth: 300, kCGImagePropertyDPIHeight: 300,
      ] as CFDictionary
    CGImageDestinationAddImage(output, page, options)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
    try Task.checkCancellation()
    try data.write(to: url, options: .withoutOverwriting)
  }
}
