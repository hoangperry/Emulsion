import Foundation

enum ColorEngine {
    private typealias RGB = SIMD3<Double>
    private static let white = 65535.0

    static func render(_ strip: Strip, frame: Frame, adjust: Adjust, maxSide: Int) throws -> Raster {
        let image = strip.image
        guard image.width > 0, image.height > 0,
              image.width <= image.pixels.count / 3 / image.height,
              maxSide >= 0, frame.rect.width > 0, frame.rect.height > 0,
              [adjust.gamma, adjust.contrast, adjust.exposure, adjust.saturation,
               adjust.cyan, adjust.magenta, adjust.yellow].allSatisfy({ $0.isFinite && abs($0) < 100 })
        else { throw CocoaError(.fileReadCorruptFile) }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let area = frame.rect.integral.intersection(bounds)
        guard !area.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let scale = maxSide > 0 ? min(1, Double(maxSide) / max(area.width, area.height)) : 1
        let w = max(1, Int((area.width * scale).rounded()))
        let h = max(1, Int((area.height * scale).rounded()))
        let rotation = (adjust.turns % 4 + 4) % 4
        let table = try curves(image, area, adjust)
        let grade = Grade(adjust)
        var output = [UInt16](repeating: 0, count: w * h * 3)
        let columns = (0..<w).map { Int(area.minX + (Double($0) + 0.5) * area.width / Double(w)) }
        for y in 0..<h {
            if y % 32 == 0 { try Task.checkCancellation() }
            let row = Int(area.minY + (Double(y) + 0.5) * area.height / Double(h)) * image.width
            for x in 0..<w {
                let i = 3 * (row + columns[x])
                let rgb = RGB(table[0][Int(image.pixels[i])], table[1][Int(image.pixels[i+1])],
                              table[2][Int(image.pixels[i+2])])
                let pixel = grade.apply(rgb)
                let rotated = switch rotation {
                case 1: x * h + h - 1 - y
                case 2: (h - 1 - y) * w + w - 1 - x
                case 3: (w - 1 - x) * h + y
                default: y * w + x
                }
                let width = rotation % 2 == 0 ? w : h
                let dest = adjust.mirrored ? rotated + width - 1 - 2 * (rotated % width) : rotated
                for c in 0..<3 {
                    output[dest * 3 + c] = UInt16(min(1, max(0, pixel[c])) * white + 0.5)
                }
            }
        }
        let result = Raster(width: rotation % 2 == 0 ? w : h,
                            height: rotation % 2 == 0 ? h : w, pixels: output)
        return adjust.dust ? try removeSpots(result) : result
    }

    // Sample in scanner coordinates so proof and export use identical film references.
    private static func sample(_ image: Raster, _ rect: CGRect, base: Bool) throws -> [[Double]] {
        let step = max(1, Int(sqrt(rect.width * rect.height / 24000)))
        var channels = [[Double]](repeating: [], count: 3)
        for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: step) {
            try Task.checkCancellation()
            for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: step) {
                let i = (y * image.width + x) * 3
                let r = Double(image.pixels[i])
                let g = Double(image.pixels[i+1])
                let b = Double(image.pixels[i+2])
                if min(r,g,b) < 8 || min(r,g,b) > white * 0.93 { continue }
                if base && !(r > 1.16 * g && g > 1.05 * b && r < white * 0.985) { continue }
                channels[0].append(r)
                channels[1].append(g)
                channels[2].append(b)
            }
        }
        return channels.map { $0.sorted() }
    }

    private static func quantile(_ sorted: [Double], _ q: Double) -> Double {
        guard !sorted.isEmpty else { return white }
        return sorted[Int((Double(sorted.count - 1) * q).rounded())]
    }

    private static func curves(_ image: Raster, _ area: CGRect, _ a: Adjust) throws -> [[Double]] {
        let exponent = max(0.05, a.gamma)
        if !a.negative {
            let direct = (0...65535).map { pow(Double($0) / white, exponent) }
            return [direct, direct, direct]
        }
        let strip = try sample(image, CGRect(x: 0, y: 0, width: image.width, height: image.height), base: true)
        let inset = area.insetBy(dx: floor(area.width * 0.035), dy: floor(area.height * 0.035))
        let frame = try sample(image, inset, base: false)
        var clear = RGB.zero
        var range = RGB.zero
        var middle = RGB.zero
        for c in 0..<3 {
            let floorValue = quantile(frame[c], 0.005)
            let shadow = quantile(frame[c], 0.995)
            let mask = strip[c].count > 100 ? quantile(strip[c], 0.94) : shadow
            // Allow for fog and differing frame exposures without stretching a flat channel.
            clear[c] = min(shadow * 1.035, max(shadow * 0.97, mask))
            range[c] = max(0.32, log(clear[c] / floorValue))
            middle[c] = log(clear[c] / quantile(frame[c], 0.5)) / range[c]
        }
        let median = min(0.75, max(0.18, middle.sum() / 3))
        let pivot = 0.5 + 0.52 * (median - 0.5)
        let slope = 6.3 * sqrt(exponent)
        let toe = 1 / (1 + exp(slope * 0.5))
        return try (0..<3).map { c in
            try Task.checkCancellation()
            let correction = min(0.055, max(-0.055, middle[c] - median)) * 0.68
            return (0...65535).map { value in
                let density = log(clear[c] / max(1, Double(value))) / range[c]
                // Anchor both endpoints as we lift dark frames or neutralize midtones.
                let t = density + (0.5 - pivot - correction) * max(0, 4 * density * (1 - density))
                let sigmoid = 1 / (1 + exp((0.5 - t) * slope))
                return 0.025 + 0.95 * (sigmoid - toe) / (1 - 2 * toe)
            }
        }
    }

    private struct Grade {
        let a: Adjust
        let gain: Double
        let bias: RGB
        init(_ a: Adjust) {
            self.a = a
            gain = pow(2, a.exposure / 2.2)
            bias = RGB(-a.cyan, -a.magenta, -a.yellow) * 0.26
        }

        func apply(_ rgb: RGB) -> RGB {
            let luma = rgb.x * 0.2126 + rgb.y * 0.7152 + rgb.z * 0.0722
            let y = min(1, max(0, luma))
            let weight = switch a.zone {
            case 1: max(0, 1 - 2 * y)
            case 2: 4 * y * (1 - y)
            case 3: max(0, 2 * y - 1)
            default: 1.0
            }
            let color = (rgb - luma) * (a.saturation * (a.negative ? 1.32 : 1)) + luma
            let adjusted = ((color - 0.5) * a.contrast + 0.5) * gain + bias
            return rgb + (adjusted - rgb) * weight
        }
    }

    // Only suppress isolated luminance outliers surrounded by a smooth neighborhood.
    private static func removeSpots(_ image: Raster) throws -> Raster {
        guard image.width >= 3, image.height >= 3 else { return image }
        let stride = 3 * image.width
        let offsets = [-stride-3, -stride, -stride+3, -3, 3, stride-3, stride, stride+3]
        let src = image.pixels
        var result = src
        for y in 1..<(image.height-1) {
            if y % 32 == 0 { try Task.checkCancellation() }
            for x in 1..<(image.width-1) {
                let i = stride * y + x * 3
                let green = Int(src[i+1])
                if abs(green - Int(src[i-2])) < 8000 { continue }
                var low = 65535, high = 0
                for offset in offsets {
                    let g = Int(src[i+1+offset])
                    low = min(low,g)
                    high = max(high,g)
                }
                guard high - low < 7000, green < low - 8000 || green > high + 8000 else { continue }
                for c in 0..<3 {
                    result[i+c] = UInt16(offsets.reduce(0) { $0 + Int(src[i+c+$1]) } / 8)
                }
            }
        }
        return Raster(width: image.width, height: image.height, pixels: result)
    }
}
