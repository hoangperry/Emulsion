import Foundation
import ImageIO
import UniformTypeIdentifiers

enum RasterIO {
    static let pixelLimit = min(120_000_000, Int(ProcessInfo.processInfo.physicalMemory / 120))

    private static func valid(_ width: Int, _ height: Int) -> Bool {
        width > 0 && height > 0 && width <= pixelLimit / height
    }

    static func read(_ url: URL) throws -> Raster {
        guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              valid(image.width, image.height),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { throw CocoaError(.fileReadCorruptFile) }
        let width = image.width, height = image.height
        // Respect embedded profiles. Preserve untagged scanner data numerically.
        let tagged = (CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any])?[kCGImagePropertyProfileName] != nil
        let target = !tagged && image.colorSpace?.model == .rgb ? image.colorSpace ?? space : space
        let flags = CGBitmapInfo.byteOrder16Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 16,
                                  bytesPerRow: width * 8, space: target, bitmapInfo: flags),
              let data = ctx.data else { throw CocoaError(.fileReadCorruptFile) }
        ctx.setBlendMode(.copy)
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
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
              let result = CGImage(width: image.width, height: image.height, bitsPerComponent: 16,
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
