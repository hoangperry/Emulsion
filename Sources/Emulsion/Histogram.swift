import SwiftUI

struct Histogram: Sendable {
  let bins: [[Int]]
  let low: Double
  let high: Double

  init(_ raster: Raster) {
    var counts = Array(repeating: Array(repeating: 0, count: 256), count: 3)
    var blacks = 0
    var whites = 0
    let pixels = raster.pixels
    for i in stride(from: 0, to: pixels.count - 2, by: 3) {
      for channel in 0..<3 {
        counts[channel][Int(pixels[i + channel]) >> 8] += 1
      }
      if min(pixels[i], pixels[i + 1], pixels[i + 2]) == 0 { blacks += 1 }
      if max(pixels[i], pixels[i + 1], pixels[i + 2]) == 65535 { whites += 1 }
    }
    bins = counts
    let n = Double(max(1, pixels.count / 3))
    low = Double(blacks) / n
    high = Double(whites) / n
  }
}

struct LevelsGraph: View {
  let data: Histogram
  var body: some View {
    VStack(spacing: 5) {
      Canvas { context, size in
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
      }.frame(height: 68).background(.black.opacity(0.5))
      HStack {
        Text(String(format: tr("Đen %.2f%%", "Black %.2f%%"), 100 * data.low))
        Spacer()
        Text("RGB").foregroundStyle(.secondary)
        Spacer()
        Text(String(format: tr("Trắng %.2f%%", "White %.2f%%"), 100 * data.high))
      }.font(.caption.monospacedDigit())
    }.help(
      tr(
        "Tỉ lệ pixel trong ảnh xem trước có ít nhất một kênh chạm 0 hoặc 65535.",
        "Percentage of preview pixels with at least one channel at 0 or 65535."))
  }
}
