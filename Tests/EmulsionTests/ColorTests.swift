import Foundation
import Testing
@testable import Emulsion

struct ColorTests {
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 16, height: 16))
    func render(_ adjust: Adjust = Adjust(), side: Int = 0) throws -> Raster {
        let pixels = (0..<256).flatMap { i -> [UInt16] in
            let value = UInt16(15000 - i * 50)
            return [4 * value, 2 * value, value]
        }
        let scan = Raster(width: 16, height: 16, pixels: pixels)
        return try ColorEngine.render(Strip(image: scan, frames: [frame]), frame: frame,
                                      adjust: adjust, maxSide: side)
    }

    @Test func orangeBaseBecomesNeutral() throws {
        let rgb = try render().pixels
        #expect(rgb[0] < 5000)
        #expect(rgb[765] > 60000)
        for i in stride(from: 0, to: rgb.count, by: 3) {
            #expect(abs(Int(rgb[i]) - Int(rgb[i + 2])) < 50)
            if i > 0 { #expect(rgb[i] >= rgb[i - 3]) }
        }
    }

    @Test func bypassAndRotation() throws {
        let raw = try render(Adjust(negative: false))
        #expect(Array(raw.pixels.prefix(3)) == [60000, 30000, 15000])
        let rotated = try render(Adjust(turns: 1, negative: false))
        #expect(rotated.pixels[45] == raw.pixels[0])
        #expect(try render(side: 8).pixels.count == 192)
    }

    @Test func correctionIsSelective() throws {
        let baseline = try render().pixels
        let corrected = try render(Adjust(cyan: 0.8, zone: 1)).pixels
        #expect(corrected[192] < baseline[192])
        #expect(corrected[765] == baseline[765])
        #expect(try render(Adjust(exposure: 1)).pixels[300] > baseline[300])
    }

    @Test func invalidCropThrows() {
        let image = Raster(width: 1, height: 1, pixels: [1, 2, 3])
        #expect(throws: (any Error).self) {
            try ColorEngine.render(Strip(image: image, frames: []), frame: Frame(rect: .zero),
                                   adjust: Adjust(), maxSide: 0)
        }
    }

    @Test func isolatedDustDoesNotReplaceEdges() throws {
        let pixels: [UInt16] = (0..<25).flatMap { i -> [UInt16] in
            let tone: UInt16 = [0, 12, 18, 19].contains(i) ? 60000 : 10000
            return [tone, tone, tone]
        }
        let scan = Raster(width: 5, height: 5, pixels: pixels)
        let result = try ColorEngine.render(Strip(image: scan, frames: []), frame: frame,
                                            adjust: Adjust(negative: false, dust: true), maxSide: 0)
        #expect(result.pixels[0] == 60000)
        #expect(result.pixels[18 * 3] == 60000)
        #expect(result.pixels[12 * 3] == 60000)
        let isolated = Raster(width: 5, height: 5, pixels: pixels.map { $0 == 60000 ? 10000 : $0 })
        var spot = isolated.pixels
        spot.replaceSubrange(36...38, with: [60000, 60000, 60000])
        let dirty = Raster(width: 5, height: 5, pixels: spot)
        let cleaned = try ColorEngine.render(Strip(image: dirty, frames: []), frame: frame,
                                             adjust: Adjust(negative: false, dust: true), maxSide: 0)
        #expect(cleaned.pixels == isolated.pixels)
    }

    @Test func gammaAndReverseRotation() throws {
        let raw = try render(Adjust(negative: false))
        let reversed = try render(Adjust(turns: -1, negative: false))
        #expect(reversed.pixels[0] == raw.pixels[45])
        let half = try render(Adjust(turns: 2, negative: false))
        #expect(half.pixels[0] == raw.pixels[765])
        let squared = try render(Adjust(gamma: 2, negative: false))
        #expect(abs(Int(squared.pixels[0]) - 54932) < 2)
    }
}
