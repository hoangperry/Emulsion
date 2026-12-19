import Foundation
import ImageIO
import UniformTypeIdentifiers

enum RasterIO {
  static let pixelLimit = min(120_000_000, Int(ProcessInfo.processInfo.physicalMemory / 120))

  private static func valid(_ width: Int, _ height: Int) -> Bool {
    width > 0 && height > 0 && width <= pixelLimit / height
  }

  // EXIF describes rows from the top, Quartz transforms use the bottom left.
  private static func transform(
    _ orientation: Int, _ w: CGFloat, _ h: CGFloat
  ) -> CGAffineTransform {
    switch orientation {
    case 2: .init(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
    case 3: .init(a: -1, b: 0, c: 0, d: -1, tx: w, ty: h)
    case 4: .init(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
    case 5: .init(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)
    case 6: .init(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: w)
    case 7: .init(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
    case 8: .init(a: 0, b: 1, c: -1, d: 0, tx: h, ty: 0)
    default: .identity
    }
  }

  static func read(_ url: URL) throws -> Raster {
    try Task.checkCancellation()
    guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let rawWidth = metadata[kCGImagePropertyPixelWidth] as? Int,
      let rawHeight = metadata[kCGImagePropertyPixelHeight] as? Int,
      valid(rawWidth, rawHeight),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
      valid(image.width, image.height),
      let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { throw CocoaError(.fileReadCorruptFile) }
    let orientation = metadata[kCGImagePropertyOrientation] as? Int ?? 1
    let rotated = (5...8).contains(orientation)
    let width = rotated ? image.height : image.width
    let height = rotated ? image.width : image.height
    // Respect embedded profiles. Preserve untagged scanner data numerically.
    let tagged = metadata[kCGImagePropertyProfileName] != nil
    let target = !tagged && image.colorSpace?.model == .rgb ? image.colorSpace ?? space : space
    let flags =
      CGBitmapInfo.byteOrder16Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
    guard
      let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 16,
        bytesPerRow: width * 8, space: target, bitmapInfo: flags),
      let data = ctx.data
    else { throw CocoaError(.fileReadCorruptFile) }
    ctx.setBlendMode(.copy)
    ctx.interpolationQuality = .none
    ctx.concatenate(transform(orientation, CGFloat(image.width), CGFloat(image.height)))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    try Task.checkCancellation()
    let rgb = data.assumingMemoryBound(to: UInt16.self)
    var pixels = [UInt16](repeating: 0, count: width * height * 3)
    for i in 0..<(width * height) {
      if i % 262144 == 0 { try Task.checkCancellation() }
      pixels[i * 3] = rgb[i * 4]
      pixels[i * 3 + 1] = rgb[i * 4 + 1]
      pixels[i * 3 + 2] = rgb[i * 4 + 2]
    }
    return Raster(width: width, height: height, pixels: pixels)
  }

  static func cgImage(_ image: Raster) throws -> CGImage {
    guard valid(image.width, image.height), image.pixels.count == image.width * image.height * 3,
      let space = CGColorSpace(name: CGColorSpace.sRGB),
      let provider = CGDataProvider(data: image.pixels.withUnsafeBytes { Data($0) } as CFData),
      let result = CGImage(
        width: image.width, height: image.height, bitsPerComponent: 16,
        bitsPerPixel: 48, bytesPerRow: image.width * 6, space: space,
        bitmapInfo: .byteOrder16Little, provider: provider, decode: nil,
        shouldInterpolate: true, intent: .defaultIntent)
    else { throw CocoaError(.fileWriteUnknown) }
    return result
  }

  static func write(_ image: Raster, to url: URL) throws {
    guard url.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
    let type: UTType
    switch url.pathExtension.lowercased() {
    case "jpg", "jpeg": type = .jpeg
    case "tif", "tiff": type = .tiff
    default: throw CocoaError(.fileWriteInvalidFileName)
    }
    let buffer = NSMutableData()
    guard let output = CGImageDestinationCreateWithData(buffer, type.identifier as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    let options = [kCGImageDestinationLossyCompressionQuality: 0.96] as CFDictionary
    CGImageDestinationAddImage(output, try cgImage(image), type == .jpeg ? options : nil)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
    try Task.checkCancellation()
    try buffer.write(to: url, options: .withoutOverwriting)
  }
}
