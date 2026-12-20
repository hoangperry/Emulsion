import CoreGraphics
import Foundation

struct PassSelection: Equatable, Sendable {
  let first: URL
  let other: URL
  let mode: PassMode
  var settings = InfraredSettings()
  var infrared: URL?
}

struct PassPreview: Sendable {
  struct Views: Sendable {
    let fit: CGImage
    let detail: CGImage
  }

  let selection: PassSelection
  let result: PassResult
  let original: Views
  let processed: Views
  let merged: Views?
  let infrared: Views?
  let repairs: Views?
  let detailLabel: String

  var firstRepair: CGPoint? {
    guard let index = result.inspection?.repairs.first else { return nil }
    let width = result.image.width
    return CGPoint(
      x: (CGFloat(index % width) + 0.5) / CGFloat(width),
      y: (CGFloat(index / width) + 0.5) / CGFloat(result.image.height))
  }

  init(_ selection: PassSelection) throws {
    let loaded = try PassProcessor.load(
      selection.first, selection.other, mode: selection.mode, settings: selection.settings,
      infrared: selection.infrared)
    let source = loaded.original
    let pass = loaded.result
    let channel = loaded.infrared
    self.selection = selection
    result = pass
    let width = source.width
    let height = source.height
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    let x = pass.focus.map { $0 % width } ?? width / 2
    let y = pass.focus.map { $0 / width } ?? height / 2
    let area = CGRect(
      x: max(0, min(x - 112, width - 224)), y: max(0, min(y - 112, height - 224)),
      width: min(width, 224), height: min(height, 224))
    detailLabel =
      "\(Int(area.width)) × \(Int(area.height)) px  ·  x \(Int(area.minX))  y \(Int(area.minY))"
    func view(_ raster: Raster, _ rect: CGRect) throws -> Raster {
      try ColorEngine.render(
        Strip(image: raster, frames: []), frame: Frame(rect: rect), adjust: Adjust(negative: false),
        maxSide: 1200)
    }
    func views(_ raster: Raster) throws -> Views {
      try Views(
        fit: RasterIO.cgImage(view(raster, bounds)), detail: RasterIO.cgImage(view(raster, area)))
    }
    original = try views(source)
    merged = try loaded.merged.map(views)
    let fit = try view(pass.image, bounds)
    let detail = try view(pass.image, area)
    processed = try Views(fit: RasterIO.cgImage(fit), detail: RasterIO.cgImage(detail))
    infrared = try channel.map(views)
    if let inspection = pass.inspection {
      repairs = try Views(
        fit: Self.highlight(inspection, fit, rect: bounds, width: width),
        detail: Self.highlight(inspection, detail, rect: area, width: width))
    } else {
      repairs = nil
    }
  }

  // Dim excluded film on the proof only. Project even subpixel repairs from
  // the same full-resolution locations used for interpolation and the count.
  private static func highlight(
    _ inspection: InfraredInspection, _ view: Raster, rect: CGRect, width: Int
  ) throws -> CGImage {
    var pixels = view.pixels
    if inspection.region.kind != .entire {
      let scaleX = rect.width / Double(view.width)
      let scaleY = rect.height / Double(view.height)
      for y in 0..<view.height {
        try Task.checkCancellation()
        let v = Int(rect.minY + (Double(y) + 0.5) * scaleY)
        for x in 0..<view.width {
          let u = Int(rect.minX + (Double(x) + 0.5) * scaleX)
          if inspection.region.contains(u, v) { continue }
          let i = (y * view.width + x) * 3
          for c in 0..<3 { pixels[i + c] /= 3 }
        }
      }
    }
    for (offset, i) in inspection.repairs.enumerated() {
      if offset.isMultiple(of: 65536) { try Task.checkCancellation() }
      let x = i % width - Int(rect.minX)
      let y = i / width - Int(rect.minY)
      guard x >= 0, x < Int(rect.width), y >= 0, y < Int(rect.height) else { continue }
      let column = x * view.width / Int(rect.width)
      let row = y * view.height / Int(rect.height)
      let index = (row * view.width + column) * 3
      pixels[index] = 65535
      pixels[index + 1] = 500
      pixels[index + 2] = 42000
    }
    return try RasterIO.cgImage(Raster(width: view.width, height: view.height, pixels: pixels))
  }

  func write(to file: URL) throws {
    guard ["tif", "tiff"].contains(file.pathExtension.lowercased()) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try RasterIO.write(result.image, to: file)
  }
}
