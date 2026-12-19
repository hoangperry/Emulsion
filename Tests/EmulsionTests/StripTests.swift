import Foundation
import Testing
@testable import Emulsion

private func makeNegative(horizontal: Bool, slope: Double) -> Raster {
    let width = horizontal ? 505 : 180
    let height = horizontal ? 180 : 505
    var pixels = [UInt16](repeating: 65535, count: width * height * 3)
    for y in 0..<height {
        for x in 0..<width {
            let u = Double((horizontal ? y : x) - 90)
            let v = Double((horizontal ? x : y) - 252)
            let distance = abs(u - slope * v)
            let position = v + slope * u + 252
            guard distance < 70, position >= 8 else { continue }
            let phase = (position - 8).truncatingRemainder(dividingBy: 152)
            if distance > 52, distance < 61, phase.truncatingRemainder(dividingBy: 19) < 8 { continue }
            let photo = distance < 48 && phase >= 4 && phase < 148
            let value: UInt16 = photo ? 14000 : 36000
            let index = (y * width + x) * 3
            pixels[index] = value
            pixels[index + 1] = value / 2
            pixels[index + 2] = value / 3
        }
    }
    return Raster(width: width, height: height, pixels: pixels)
}

@Test(arguments: [false, true])
func separatesSkewedFilm(horizontal: Bool) throws {
    let strip = StripDetector.detect(makeNegative(horizontal: horizontal, slope: horizontal ? 0.045 : -0.045))
    #expect(strip.frames.count == 4)
    #expect(strip.frames.map(\.partial) == [false, false, false, true])
    for frame in strip.frames.prefix(3) {
        let rect = frame.rect
        #expect(abs((horizontal ? rect.width : rect.height) - 144) < 7)
        #expect(abs((horizontal ? rect.height : rect.width) - 96) < 7)
        #expect(abs((horizontal ? rect.midY : rect.midX) - 90) < 3)
    }
    let first = try #require(strip.frames.first)
    #expect(abs((horizontal ? first.rect.minX : first.rect.minY) - 12) < 4)
}

@Test func preservesIndividualFrame() {
    let image = Raster(width: 150, height: 100, pixels: .init(repeating: 22000, count: 45000))
    let strip = StripDetector.detect(image)
    #expect(strip.frames.map(\.rect) == [CGRect(x: 0, y: 0, width: 150, height: 100)])
    #expect(strip.image.pixels == image.pixels)
}
