import SwiftUI

struct QualityMap: View {
  let image: CGImage
  let check: QualityCheck
  let layer: QualityLayer
  @State private var selection = 0
  private var points: [CGPoint] { check.summary.spots }
  private var size: CGSize { CGSize(width: image.width, height: image.height) }

  var body: some View {
    VStack(spacing: 10) {
      GeometryReader { geo in
        let fit = ProofLayout.previewSize(image, in: geo.size, zoom: 1)
        let scale = fit.width / size.width
        Image(decorative: image, scale: 1).resizable().interpolation(.high)
          .frame(width: fit.width, height: fit.height)
          .overlay { overlay(scale: scale) }
          .contentShape(Rectangle())
          .onTapGesture { location in
            guard layer == .dust, !points.isEmpty else { return }
            let candidates = points
            func distance(_ i: Int) -> CGFloat {
              hypot(candidates[i].x * scale - location.x, candidates[i].y * scale - location.y)
            }
            selection = candidates.indices.min { distance($0) < distance($1) } ?? 0
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      if layer == .dust, points.indices.contains(selection) {
        loupe(points[selection])
      }
    }
    .padding(12)
  }

  @ViewBuilder private func overlay(scale: CGFloat) -> some View {
    switch layer {
    case .limits:
      if let mask = check.mask {
        Image(decorative: mask, scale: 1).resizable().interpolation(.none)
      }
    case .dust:
      Canvas { context, _ in
        for (i, point) in points.enumerated() {
          let radius: CGFloat = i == selection ? 9 : 4.5
          let rect = CGRect(
            x: point.x * scale - radius, y: point.y * scale - radius,
            width: radius * 2, height: radius * 2)
          let circle = Path(ellipseIn: rect)
          context.stroke(circle, with: .color(.black.opacity(0.8)), lineWidth: 3)
          context.stroke(circle, with: .color(i == selection ? amber : .cyan), lineWidth: 1.5)
        }
      }
    case .edges:
      Canvas { context, canvas in
        if check.summary.partial {
          context.stroke(
            Path(CGRect(origin: .zero, size: canvas)), with: .color(amber),
            style: StrokeStyle(lineWidth: 5, dash: [5, 4]))
        }
        for edge in check.summary.edges {
          let rect = edge.region(size).applying(CGAffineTransform(scaleX: scale, y: scale))
          context.fill(Path(rect), with: .color(amber.opacity(0.4)))
          context.stroke(Path(rect), with: .color(amber), lineWidth: 2)
        }
      }
    case .none: EmptyView()
    }
  }

  private func loupe(_ point: CGPoint) -> some View {
    HStack(spacing: 12) {
      let rect = CGRect(x: point.x - 32, y: point.y - 24, width: 64, height: 48).integral
      if let crop = image.cropping(to: rect) {
        Image(decorative: crop, scale: 1).resizable().interpolation(.none).scaledToFit()
          .frame(width: 131, height: 98)
      }
      VStack(alignment: .leading, spacing: 7) {
        HStack {
          Button {
            selection = (selection + points.count - 1) % points.count
          } label: {
            Image(systemName: "chevron.left")
          }
          .accessibilityLabel(tr("Đốm trước", "Previous spot"))
          Text("\(selection + 1) / \(points.count)").monospacedDigit()
          Button {
            selection = (selection + 1) % points.count
          } label: {
            Image(systemName: "chevron.right")
          }
          .accessibilityLabel(tr("Đốm tiếp theo", "Next spot"))
        }.controlSize(.small)
        Text("x \(Int(point.x))  ·  y \(Int(point.y)) px").monospacedDigit().foregroundStyle(amber)
        Text(tr("Bấm vào vòng tròn để xem gần.", "Click a circle for a closer look."))
          .foregroundStyle(.secondary)
      }.font(.callout)
    }
  }
}
