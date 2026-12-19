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
  let strips: [CGRect]
  let pitch: CGFloat

  init(aspects: [CGFloat], style: ContactSheet.Style = .classic) throws {
    guard (1...64).contains(aspects.count), aspects.allSatisfy({ $0.isFinite && $0 > 0 })
    else { throw CocoaError(.fileReadCorruptFile) }
    switch style {
    case .classic: self.init(classic: aspects)
    case .filmstrip: self.init(film: aspects)
    }
  }

  // Justify each row by its photographs' actual proportions. Reserve enough space
  // for the frame number even when the crop is an exceptionally thin sliver.
  private init(classic aspects: [CGFloat]) {
    strips = []
    pitch = 0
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
  enum Style: Sendable {
    case filmstrip, classic
  }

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
  let base: FilmBase?
  let scannedEdges: Bool
  let fullRoll: Bool

  init(
    strip: Strip, frames: [Frame], edits: [Adjust], indices: [Int], negative: Bool,
    style: Style = .classic, scannedEdges: Bool = false, reverseStrip: Bool = false,
    fullRoll: Bool = false
  ) throws {
    guard (1...64).contains(indices.count), frames.count == edits.count,
      indices.allSatisfy(frames.indices.contains), Set(indices).count == indices.count
    else { throw CocoaError(.fileReadCorruptFile) }
    guard !fullRoll || style == .filmstrip else { throw CocoaError(.fileReadCorruptFile) }
    let reversed = style == .filmstrip && reverseStrip
    let order = reversed ? Array(indices.reversed()) : indices
    let film: ScannedFilm?
    if scannedEdges {
      guard negative, style == .filmstrip,
        let source = ScannedFilm(
          strip: strip, frames: frames, edits: edits, indices: order, reverseStrip: reversed)
      else { throw CocoaError(.fileReadCorruptFile) }
      film = source
    } else {
      film = nil
    }
    let direction =
      film?.orientation
      ?? ScannedFilm.orientation(
        frames, horizontal: strip.image.width >= strip.image.height, reversed: reversed)
    let bounds = CGRect(x: 0, y: 0, width: strip.image.width, height: strip.image.height)
    let sources = try order.enumerated().map { offset, i in
      guard !frames[i].rect.isEmpty, bounds.contains(frames[i].rect), edits[i].isValid
      else { throw CocoaError(.fileReadCorruptFile) }
      let aligned = style == .filmstrip && edits[i].negative && (negative || fullRoll)
      return Source(
        frame: film?.exposures[offset] ?? frames[i], edit: edits[i],
        direction: aligned ? direction : nil, negative: negative,
        number: FilmLabel.stripIndex(
          i, count: frames.count, reversed: reversed && (fullRoll || !scannedEdges)) + 1)
    }
    let grid = try Self.layout(sources, style: style, scanned: scannedEdges, fullRoll: fullRoll)
    self.negative = negative
    self.scannedEdges = scannedEdges
    self.fullRoll = fullRoll
    base =
      negative && style == .filmstrip && (!scannedEdges || fullRoll)
      ? Self.rebate(strip, edits: order.map { edits[$0] }) : nil
    tiles = try sources.enumerated().map { offset, source in
      try Task.checkCancellation()
      let photo = grid.boxes[fullRoll ? 0 : offset]
      let size = fullRoll && scannedEdges ? grid.pitch * 8 : max(photo.width, photo.height)
      return try source.tile(strip: strip, maxSide: Int(ceil(size)))
    }
    layout = grid
  }

  private static func layout(
    _ sources: [Source], style: Style, scanned: Bool, fullRoll: Bool
  ) throws -> ContactSheetLayout {
    if fullRoll {
      guard sources.count <= 40 else { throw RollNumberError() }
      return ContactSheetLayout(film: Array(repeating: 1.5, count: 40), fullRoll: true)
    }
    if scanned { return ContactSheetLayout(scanned: sources.map(\.size)) }
    return try ContactSheetLayout(
      aspects: sources.map { $0.size.width / $0.size.height }, style: style)
  }

  private struct Source {
    let frame: Frame
    let edit: Adjust
    let direction: Adjust?
    let negative: Bool
    let number: Int

    var size: CGSize {
      let crop = frame.rect.integral.size
      return (direction ?? edit).turns.isMultiple(of: 2)
        ? crop : CGSize(width: crop.height, height: crop.width)
    }

    func tile(strip: Strip, maxSide: Int) throws -> Tile {
      var oriented = edit
      if let direction {
        oriented.turns = direction.turns
        oriented.mirrored = direction.mirrored
      }
      let raster = try ContactSheet.raster(
        strip, frame: frame, edit: oriented, negative: negative, maxSide: maxSide)
      return Tile(
        image: try RasterIO.cgImage(raster), number: number, partial: frame.partial,
        simulated: negative && !edit.negative, dimensions: size)
    }
  }

  private static func rebate(_ strip: Strip, edits: [Adjust]) -> FilmBase? {
    guard edits.contains(where: \.negative), strip.image.hasValidDimensions else { return nil }
    if let sample = edits.first(where: { $0.negative && $0.filmBase != nil })?.filmBase {
      return sample
    }
    let horizontal = strip.image.width > strip.image.height
    let gaps = zip(strip.frames, strip.frames.dropFirst()).compactMap { a, b -> FilmBase? in
      let gap = horizontal ? b.rect.minX - a.rect.maxX : b.rect.minY - a.rect.maxY
      let span = horizontal ? a.rect.height : a.rect.width
      guard gap >= 6 && gap < span * 0.25 else { return nil }
      let point =
        horizontal
        ? CGPoint(x: a.rect.maxX + gap / 2, y: a.rect.midY)
        : CGPoint(x: a.rect.midX, y: a.rect.maxY + gap / 2)
      return try? ColorEngine.sampleFilmBase(strip.image, at: point)
    }.sorted { $0.green < $1.green }
    if !gaps.isEmpty { return gaps[gaps.count / 2] }
    return strip.balance?.estimatedBase
  }

  static func raster(
    _ strip: Strip, frame: Frame, edit: Adjust, negative: Bool, maxSide: Int
  ) throws -> Raster {
    // Keep the scanner's film mask intact. Only an imported positive needs a simulated negative.
    let source = Adjust(turns: edit.turns, mirrored: edit.mirrored, negative: false)
    let image = try ColorEngine.render(
      strip, frame: frame, adjust: negative && edit.negative ? source : edit, maxSide: maxSide,
      averageArea: true)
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
