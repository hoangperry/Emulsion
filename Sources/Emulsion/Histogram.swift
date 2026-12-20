import SwiftUI

struct Histogram: Sendable {
  let bins: [[Int]]
  let low: Double
  let high: Double

  init(_ raster: Raster, area: CGRect? = nil) {
    var counts = Array(repeating: Array(repeating: 0, count: 256), count: 3)
    var blacks = 0
    var whites = 0
    let pixels = raster.pixels
    guard raster.hasValidDimensions else {
      bins = counts
      low = 0
      high = 0
      return
    }
    let bounds = CGRect(x: 0, y: 0, width: raster.width, height: raster.height)
    let crop = (area ?? bounds).intersection(bounds)
    let region = crop.isEmpty ? bounds : crop
    // Round toward the picture, tolerating sub-pixel floating point noise
    // when normalized bounds map back to an integer on the original raster.
    let left = Int(ceil(region.minX - 1e-7))
    let right = max(left, Int(floor(region.maxX + 1e-7)))
    let top = Int(ceil(region.minY - 1e-7))
    let bottom = max(top, Int(floor(region.maxY + 1e-7)))
    for y in top..<bottom {
      for x in left..<right {
        let i = (y * raster.width + x) * 3
        for channel in 0..<3 {
          counts[channel][Int(pixels[i + channel]) >> 8] += 1
        }
        if min(pixels[i], pixels[i + 1], pixels[i + 2]) == 0 { blacks += 1 }
        if max(pixels[i], pixels[i + 1], pixels[i + 2]) == 65535 { whites += 1 }
      }
    }
    bins = counts
    let n = Double(max(1, (right - left) * (bottom - top)))
    low = Double(blacks) / n
    high = Double(whites) / n
  }
}

struct LevelsGraph: View {
  let data: Histogram?
  var body: some View {
    VStack(spacing: 5) {
      Canvas { context, size in
        var guides = Path()
        for index in 1...3 {
          let x = size.width * CGFloat(index) / 4
          guides.move(to: CGPoint(x: x, y: 0))
          guides.addLine(to: CGPoint(x: x, y: size.height))
        }
        context.stroke(guides, with: .color(.white.opacity(0.14)), lineWidth: 0.6)
        guard let data else { return }
        let peak = Double(data.bins.compactMap { $0.max() }.max() ?? 1)
        context.blendMode = .screen
        for (index, color) in [Color.red, .green, .blue].enumerated() {
          var path = Path()
          path.move(to: CGPoint(x: 0, y: size.height))
          for (i, n) in data.bins[index].enumerated() {
            let y = size.height * (1 - sqrt(Double(n) / max(1, peak)))
            path.addLine(to: CGPoint(x: Double(i) * size.width / 255, y: y))
          }
          path.addLine(to: CGPoint(x: size.width, y: size.height))
          context.fill(path, with: .color(color.opacity(0.52)))
          context.stroke(path, with: .color(color), lineWidth: 0.8)
        }
      }.frame(height: 60).background(.black.opacity(0.42))
        .clipShape(RoundedRectangle(cornerRadius: 4))
      HStack {
        Text(data.map { String(format: tr("Đen %.2f%%", "Black %.2f%%"), 100 * $0.low) } ?? "—")
        Spacer()
        Text("RGB").tracking(0.8)
        Spacer()
        Text(data.map { String(format: tr("Trắng %.2f%%", "White %.2f%%"), 100 * $0.high) } ?? "—")
      }.font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
    }.help(
      tr(
        "Tỉ lệ pixel trong ảnh xem trước có ít nhất một kênh chạm 0 hoặc 65535.",
        "Percentage of preview pixels with at least one channel at 0 or 65535."))
  }
}
