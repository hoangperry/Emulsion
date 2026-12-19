import Foundation

// Estimate a relative gain per scanner column from unexposed inter-frame gaps.
// Work in scanner coordinates even though the frame boundaries are deskewed.
enum FlatField {
    static func compensate(_ image: Raster, rows: [Range<Int>], span: Range<Int>,
                           horizontal: Bool, slope: Double) -> Raster? {
        let length = max(image.width,image.height), width = min(image.width,image.height)
        let gaps = zip(rows,rows.dropFirst()).compactMap { a,b -> Int? in
            let size = b.lowerBound-a.upperBound
            guard size > max(7,span.count/55), size < span.count/4 else { return nil }
            return a.upperBound + size/2
        }
        guard gaps.count >= 2 else { return nil }
        let cosine = 1 / sqrt(1+slope*slope)
        func column(_ u:Int,_ v:Int) -> Int {
            let mid = Double(width-1)/2
            return Int((mid+cosine*(Double(u)-mid+slope*(Double(v)-Double(length-1)/2))).rounded())
        }
        func offset(_ u:Int,_ v:Int) -> Int {
            3 * (horizontal ? u*image.width+v : v*image.width+u)
        }
        var gains = Array(repeating: SIMD3<Double>(repeating:1), count:width)
        let step = max(1,span.count/500)
        for c in 0...2 {
            var samples = [[Double]](repeating:[],count:width)
            for v in gaps {
                let line = span.map { u in
                    (-2...2).map { d in Double(image.pixels[offset(u,v+d)+c]) }.sorted()[2]
                }
                let median = line.sorted()[line.count/2]
                guard median > 500, median < 63000 else { continue }
                for (i,value) in line.enumerated() {
                    let x = column(span.lowerBound+i,v)
                    if samples.indices.contains(x), value > median*0.79, value < median*1.21 {
                        samples[x].append(median/value)
                    }
                }
            }
            var previous = 1.0
            var first: Int?
            for x in 0..<width {
                let values = samples[max(0,x-step)...min(width-1,x+step)].flatMap{$0}.sorted()
                if values.count >= step*2 {
                    previous = values[values.count/2]
                    if first == nil { first = x }
                }
                gains[x][c] = previous
            }
            guard let start = first else { return nil }
            for x in 0..<start { gains[x][c] = gains[start][c] }
        }
        var pixels = image.pixels
        for v in 0..<length {
            if Task.isCancelled { return nil }
            for u in span {
                let x = column(u,v)
                guard gains.indices.contains(x) else { continue }
                let i = offset(u,v)
                for c in 0...2 {
                    pixels[i+c] = UInt16(min(65535, Double(pixels[i+c])*gains[x][c]+0.5))
                }
            }
        }
        return Raster(width:image.width,height:image.height,pixels:pixels)
    }
}
