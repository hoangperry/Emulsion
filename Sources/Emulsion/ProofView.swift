import SwiftUI

enum ProofLayout {
  static func nativeSize(_ image: CGImage, scale: CGFloat) -> CGSize {
    let pixelsPerPoint = scale.isFinite && scale > 0 ? scale : 1
    return CGSize(
      width: CGFloat(image.width) / pixelsPerPoint, height: CGFloat(image.height) / pixelsPerPoint)
  }

  static func previewSize(_ image: CGImage, in viewport: CGSize, zoom: Int) -> CGSize {
    let width = CGFloat(image.width)
    let height = CGFloat(image.height)
    let scale = min(viewport.width / width, viewport.height / height) * CGFloat(zoom)
    return CGSize(width: width * scale, height: height * scale)
  }
}

struct ProofView: View {
  let studio: Studio
  let image: CGImage
  @Environment(\.displayScale) private var displayScale
  @State private var zoom = 1

  var body: some View {
    GeometryReader { geo in
      let inspecting = studio.snapshot.actualPixels
      let pending = inspecting && !studio.nativeReady
      // Keep the last full-size canvas in place while edits render so panning survives.
      let nativeCanvas = inspecting && studio.rendered?.actualPixels == true
      let size =
        nativeCanvas
        ? ProofLayout.nativeSize(image, scale: displayScale)
        : ProofLayout.previewSize(image, in: geo.size, zoom: zoom)
      ScrollView([.horizontal, .vertical]) {
        Image(decorative: image, scale: 1)
          .resizable().interpolation(nativeCanvas ? .none : .high)
          .frame(width: size.width, height: size.height)
          .opacity(pending ? 0.25 : 1)
          .frame(minWidth: geo.size.width, minHeight: geo.size.height)
          .contentShape(Rectangle())
          .onTapGesture(count: 2) { showPreview(!inspecting && zoom == 1 ? 2 : 1) }
      }
      .defaultScrollAnchor(.center)
      .overlay {
        if pending {
          HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(tr("Đang dựng ảnh 1:1…", "Rendering 1:1…"))
          }
          .font(.callout).padding(.horizontal, 14).padding(.vertical, 8)
          .background(.black.opacity(0.8), in: Capsule()).allowsHitTesting(false)
        }
      }
      .overlay(alignment: .bottomTrailing) { controls(inspecting: inspecting) }
    }
  }

  private func controls(inspecting: Bool) -> some View {
    HStack(spacing: 3) {
      ForEach([1, 2, 4], id: \.self) { value in
        zoomButton(
          value == 1 ? tr("Vừa", "Fit") : "\(value)×", selected: !inspecting && zoom == value
        ) {
          showPreview(value)
        }
      }
      Divider().frame(height: 14)
      zoomButton("1:1", selected: inspecting) { studio.actualPixels = true }
        .disabled(!studio.canInspect)
        .help(
          studio.canInspect
            ? tr(
              "Mỗi điểm ảnh gốc ứng với một điểm ảnh màn hình. Cuộn để xem chi tiết.",
              "One image pixel per display pixel. Scroll to inspect details.")
            : tr(
              "Cắt khung xuống tối đa 32 MP để xem 1:1.",
              "Crop the frame to 32 MP or less to view it at 1:1."))
    }
    .buttonStyle(.plain).font(.caption.weight(.semibold).monospacedDigit())
    .padding(4).background(.black.opacity(0.78), in: Capsule()).padding(12)
  }

  private func zoomButton(_ title: String, selected: Bool, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Text(title).frame(minWidth: 34, minHeight: 24)
        .foregroundStyle(selected ? Color.black : Color.white)
        .background(selected ? amber : Color.clear, in: Capsule())
        .contentShape(Rectangle())
    }
    .accessibilityAddTraits(selected ? .isSelected : [])
  }

  private func showPreview(_ value: Int) {
    studio.actualPixels = false
    zoom = value
  }
}
