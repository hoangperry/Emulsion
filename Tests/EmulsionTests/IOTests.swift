import Foundation
import ImageIO
import Testing
@testable import Emulsion

struct IOTests {
    private let sample = Raster(
        width: 2, height: 2,
        pixels: [1, 257, 32000, 65535, 65534, 196, 67, 315, 59221, 4462, 9, 0]
    )

    @Test func tiffPreservesSamplesAndExistingFile() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).tiff")
        defer { try? FileManager.default.removeItem(at: file) }
        try RasterIO.write(sample, to: file)
        let original = try Data(contentsOf: file)
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.bitsPerComponent == 16)
        #expect(image.colorSpace?.name == CGColorSpace.sRGB)
        #expect(try RasterIO.read(file).pixels == sample.pixels)
        #expect(throws: (any Error).self) { try RasterIO.write(sample, to: file) }
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func jpegRoundTrip() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).JPG")
        defer { try? FileManager.default.removeItem(at: file) }
        try RasterIO.write(sample, to: file)
        #expect(try Data(contentsOf: file).starts(with: [0xff, 0xd8]))
        #expect(try RasterIO.read(file).pixels.count == 12)
    }

    @Test func rejectsMalformedRaster() {
        for width in [-1, 0, 1, Int.max] {
            #expect(throws: (any Error).self) {
                try RasterIO.cgImage(Raster(width: width, height: 1, pixels: []))
            }
        }
    }

    @Test func originalStrip() throws {
        guard let path = ProcessInfo.processInfo.environment["EMULSION_IO_FIXTURE"] else { return }
        let file = URL(fileURLWithPath: path)
        let strip = try RasterIO.read(file)
        #expect(strip.width == 2206 && strip.height == 10408)
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        // This scanner file stores packed little-endian RGB starting at byte 8.
        let equal = strip.pixels.withUnsafeBytes { raw in
            bytes.withUnsafeBytes { data in
                guard data.count >= 8 + raw.count, let a = data.baseAddress, let b = raw.baseAddress else { return false }
                return memcmp(a + 8, b, raw.count) == 0
            }
        }
        #expect(equal)
    }
}
