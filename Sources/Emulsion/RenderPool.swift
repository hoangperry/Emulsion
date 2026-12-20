import CoreGraphics
import Foundation

extension Adjust {
  // Individual prints add the decorative border after color, detail and orientation.
  func framed(_ image: Raster) throws -> Raster {
    try whiteFrame == true ? WhiteFrame.render(image) : image
  }
}

enum RenderPool {
  struct Preview: Sendable {
    let image: CGImage
    let histogram: Histogram?
  }
  static func thumbnails(
    _ strip: Strip, frames: [Frame], edits: [Adjust]
  ) async throws -> [CGImage] {
    try await render(strip, frames: frames, edits: edits, size: 210, measure: false).map(\.image)
  }
  static func render(
    _ strip: Strip, frames: [Frame], edits: [Adjust], size: Int, measure: Bool,
    individualPhoto: Bool = false
  ) async throws -> [Preview] {
    guard frames.count == edits.count else { throw CocoaError(.fileReadCorruptFile) }
    return try await withThrowingTaskGroup(of: (Int, Preview).self) { group in
      var result: [(Int, Preview)] = []
      func enqueue(_ i: Int) {
        group.addTask {
          try Task.checkCancellation()
          let buffer = try ColorEngine.render(
            strip, frame: frames[i], adjust: edits[i], maxSide: size)
          let histogram =
            measure && i == 0
            ? Histogram(
              buffer,
              area: FilmBorder(strip, frame: frames[i], edit: edits[i]).histogramArea(
                in: buffer, edit: edits[i])) : nil
          let photo = try individualPhoto ? edits[i].framed(buffer) : buffer
          return (i, Preview(image: try RasterIO.cgImage(photo), histogram: histogram))
        }
      }
      let limit = min(7, frames.count)
      for i in 0..<limit { enqueue(i) }
      while let item = try await group.next() {
        try Task.checkCancellation()
        result.append(item)
        let next = limit + result.count - 1
        if next < frames.count { enqueue(next) }
      }
      return result.sorted { $0.0 < $1.0 }.map(\.1)
    }
  }
}

enum ScanArea {
  static let key = "TPU8x10.v1"
  static func values(_ rect: CGRect) -> [Double] {
    [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height]
  }
  static func decode(_ numbers: [Double], mount: ScanMount = .glass) -> CGRect? {
    guard numbers.count == 4, numbers.allSatisfy(\.isFinite) else { return nil }
    let rect = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    return mount.contains(rect) ? rect : nil
  }
  static func fits(_ area: CGRect, dpi: Int, mount: ScanMount = .glass) -> Bool {
    let count = area.width * area.height * pow(Double(dpi) / 25.4, 2)
    return count >= 1000 && count <= Double(RasterIO.pixelLimit - 1_000_000)
      && mount.contains(area)
  }
}
