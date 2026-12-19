import Foundation

enum StripDetector {
    static func detect(_ input: Raster) -> Strip {
        let bounds = CGRect(x: 0, y: 0, width: input.width, height: input.height)
        let fallback = Strip(image: input, frames: [Frame(rect: bounds)])
        let horizontal = input.width > input.height
        let width = min(input.width, input.height)
        let length = max(input.width, input.height)
        guard width >= 40, length > width * 5 / 3,
              let film = estimate(input, width, length, horizontal) else { return fallback }
        let image = rotate(input, horizontal ? -film.slope : film.slope)
        let radius = Int(film.width * 0.333)
        let center = Int(film.center.rounded())
        guard center >= radius, center + radius <= width else { return fallback }
        let span = (center - radius)..<(center + radius)
        let rows = exposures(image, span, length, horizontal, film.width)
        guard rows.count >= 2, rows.contains(where: { Double($0.count) > film.width * 0.87 }) else {
            return fallback
        }
        let margin = Int(ceil(abs(film.slope) * Double(radius + abs(center - width / 2))))
        let frames = rows.map { interval in
            let row = interval.clamped(to: margin..<(length - margin))
            let rect = horizontal
                ? CGRect(x: row.lowerBound, y: span.lowerBound, width: row.count, height: span.count)
                : CGRect(x: span.lowerBound, y: row.lowerBound, width: span.count, height: row.count)
            return Frame(rect: rect, partial: Double(row.count) < film.width * 0.91)
        }
        if let balanced = FlatField.compensate(image,rows:rows,span:span,horizontal:horizontal,slope:film.slope) {
            return Strip(image:balanced,frames:frames,corrected:true)
        }
        return Strip(image: image, frames: frames)
    }

    private struct Film {
        let center: Double
        let width: Double
        let slope: Double
    }

    private static func estimate(_ image: Raster, _ width: Int, _ length: Int, _ horizontal: Bool) -> Film? {
        var edges: [(position: Double, center: Double, width: Double)] = []
        for v in stride(from: 0, to: length, by: max(1, length / 240)) {
            func isFilm(_ u: Int) -> Bool {
                let i = horizontal ? u * image.width + v : v * image.width + u
                return image.pixels[i * 3 + 1] < 55000
            }
            guard let left = (0..<width).first(where: isFilm),
                  let right = (0..<width).last(where: isFilm), right - left > width / 4 else { continue }
            edges.append((Double(v), Double(left + right + 1) / 2, Double(right - left + 1)))
        }
        guard edges.count > 24 else { return nil }
        let diameter = edges.map(\.width).sorted()[edges.count / 2]
        let sample = edges.filter { abs($0.width - diameter) < diameter * 0.025 }
        guard sample.count >= edges.count / 2 else { return nil }
        // Median slopes between distant pairs reject dust and clipped strip ends.
        let half = sample.count / 2
        let slopes = (0..<half).map { i -> Double in
            let a = sample[i], b = sample[i + half]
            return (b.center - a.center) / (b.position - a.position)
        }
        let slope = slopes.sorted()[half / 2]
        guard abs(slope) <= 0.25 else { return nil }
        let centers = sample.map { $0.center - slope * ($0.position - Double(length) / 2) }
        let center = centers.sorted()[sample.count / 2]
        let cosine = 1 / sqrt(1 + slope * slope)
        let mid = Double(width) / 2
        return Film(center: mid + (center - mid) * cosine, width: diameter * cosine, slope: slope)
    }

    private static func exposures(_ image: Raster, _ span: Range<Int>, _ length: Int,
                                  _ horizontal: Bool, _ diameter: Double) -> [Range<Int>] {
        let columns = Array(stride(from: span.lowerBound, to: span.upperBound, by: max(1, span.count / 80)))
        func red(_ u: Int, _ v: Int) -> Double {
            let i = horizontal ? u * image.width + v : v * image.width + u
            return Double(image.pixels[3 * i])
        }
        let means = (0..<length).map { v in
            columns.reduce(0.0) { $0 + red($1, v) } / Double(columns.count)
        }
        let visible = means.indices.filter { means[$0] < 61000 }.sorted { means[$0] > means[$1] }
        guard visible.count > length / 3 else { return [] }
        // Model the clear film separately per column to tolerate uneven scanner illumination.
        let clear = visible.dropFirst(visible.count / 200).prefix(max(1, visible.count / 40))
        let base = columns.map { u in clear.map { red(u, $0) }.sorted()[clear.count / 2] }
        let total = base.reduce(0, +)
        let occupied = means.indices.map { v in
            guard means[v] < 61000 else { return false }
            let deviation = columns.indices.reduce(0.0) { $0 + abs(red(columns[$1], v) - base[$1]) }
            let nearEnd = Double(min(v, length - v)) < diameter * 0.15
            return deviation > total * (nearEnd ? 0.05 : 0.04)
        }
        let gap = max(2, Int(diameter * 0.009))
        let inset = max(1, Int(diameter * 0.005))
        var start = 0, end = 0
        var result: [Range<Int>] = []
        for v in 0...(length + gap) {
            if v < length && occupied[v] {
                if end <= start { start = v }
                end = v + 1
            } else if end > start && v + 1 - end >= gap {
                if Double(end - start) > diameter * 0.16 {
                    let lower = start == 0 ? 0 : start + inset
                    let upper = end == length ? end : end - inset
                    result.append(lower..<upper)
                }
                start = end
            }
        }
        return result
    }

    private static func rotate(_ image: Raster, _ slope: Double) -> Raster {
        guard abs(slope) * Double(max(image.width, image.height)) >= 0.5 else { return image }
        let cosine = 1 / sqrt(1 + slope * slope), sine = slope * cosine
        let w = image.width, h = image.height
        let cx = Double(w - 1) / 2, cy = Double(h - 1) / 2
        var pixels = [UInt16](repeating: .max, count: image.pixels.count)
        for y in 0..<h {
            if Task.isCancelled { return image }
            let dx = cx + sine * (Double(y) - cy)
            let dy = cy + cosine * (Double(y) - cy)
            for x in 0..<w {
                let u = dx + cosine * (Double(x) - cx)
                let v = dy - sine * (Double(x) - cx)
                guard u >= 0, v >= 0, u < Double(w - 1), v < Double(h - 1) else { continue }
                let i = (Int(v) * w + Int(u)) * 3
                let fx = u - Double(Int(u)), fy = v - Double(Int(v))
                for c in 0..<3 {
                    let a = i + c, b = a + w * 3
                    let top = Double(image.pixels[a]) * (1 - fx) + Double(image.pixels[a + 3]) * fx
                    let bottom = Double(image.pixels[b]) * (1 - fx) + Double(image.pixels[b + 3]) * fx
                    pixels[(y * w + x) * 3 + c] = UInt16(top * (1 - fy) + bottom * fy + 0.5)
                }
            }
        }
        return Raster(width: w, height: h, pixels: pixels)
    }
}
