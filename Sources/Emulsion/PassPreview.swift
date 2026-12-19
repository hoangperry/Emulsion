import CoreGraphics
import Foundation

struct PassSelection: Equatable, Sendable {
  let first: URL
  let other: URL
  let mode: PassMode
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
  let repairs: CGImage?
  let detailLabel: String

  init(_ selection: PassSelection) throws {
    let (source, pass) = try PassProcessor.load(
      selection.first, selection.other, mode: selection.mode)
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
    original = try Views(
      fit: RasterIO.cgImage(view(source, bounds)), detail: RasterIO.cgImage(view(source, area)))
    let fit = try view(pass.image, bounds)
    processed = try Views(
      fit: RasterIO.cgImage(fit), detail: RasterIO.cgImage(view(pass.image, area)))
    repairs = try selection.mode == .infrared ? Self.highlight(source, pass.image, fit) : nil
  }

  // A defect may occupy less than one preview pixel. Project every changed location
  // onto the proof rather than subsampling the full-resolution mask.
  private static func highlight(
    _ source: Raster, _ output: Raster, _ fit: Raster
  ) throws -> CGImage {
    var pixels = fit.pixels
    for y in 0..<source.height {
      if y.isMultiple(of: 32) { try Task.checkCancellation() }
      for x in 0..<source.width {
        let i = (y * source.width + x) * 3
        guard
          source.pixels[i] != output.pixels[i]
            || source.pixels[i + 1] != output.pixels[i + 1]
            || source.pixels[i + 2] != output.pixels[i + 2]
        else { continue }
        let column = x * fit.width / source.width
        let row = y * fit.height / source.height
        let index = (row * fit.width + column) * 3
        pixels[index] = 65535
        pixels[index + 1] = 500
        pixels[index + 2] = 42000
      }
    }
    return try RasterIO.cgImage(Raster(width: fit.width, height: fit.height, pixels: pixels))
  }

  func write(to file: URL) throws {
    guard ["tif", "tiff"].contains(file.pathExtension.lowercased()) else {
      throw CocoaError(.fileWriteInvalidFileName)
    }
    try RasterIO.write(result.image, to: file)
  }
}
