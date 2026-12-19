import SwiftUI

struct FrameMap: View {
  @Bindable var studio: Studio
  @State private var action = 0
  @State private var drawn: CGRect?
  @State private var reset = false
  @State private var zoom = 1.0

  var body: some View {
    VStack(spacing: 10) {
      HStack {
        Picker(tr("Công cụ", "Tool"), selection: $action) {
          Text(tr("Sửa khung", "Edit")).tag(0)
          Text(tr("Thêm", "Add")).tag(1)
          Text(tr("Hút nền", "Sample Base")).tag(2)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 235)
        let zoomLabel = tr("Thu phóng dải phim", "Filmstrip Zoom")
        Slider(value: $zoom, in: 1...6).frame(width: 80).help(zoomLabel)
          .accessibilityLabel(zoomLabel)
        Button(tr("Bỏ khung", "Remove Frame")) { studio.removeFrame() }.disabled(
          studio.frames.count < 2)
        Button(tr("Khôi phục", "Reset")) { reset = true }
      }.controlSize(.small)
      if let image = studio.overview, let source = studio.strip?.image {
        GeometryReader { geo in
          let w = Double(source.width)
          let h = Double(source.height)
          let factor = min(geo.size.width / w, geo.size.height / h) * zoom
          let size = CGSize(width: w * factor, height: h * factor)
          ScrollView([.horizontal, .vertical]) {
            picture(image).frame(width: size.width, height: size.height)
              .overlay { borders(factor) }
              .contentShape(Rectangle())
              .gesture(
                DragGesture(minimumDistance: 0)
                  .onChanged { value in
                    if action != 2 {
                      drawn =
                        CGRect(origin: value.startLocation, size: value.translation).standardized
                    }
                  }.onEnded { value in
                    defer { drawn = nil }
                    guard factor > 0 else { return }
                    let point = CGPoint(
                      x: value.startLocation.x / factor, y: value.startLocation.y / factor)
                    if action == 2 {
                      do {
                        studio.adjust.filmBase = try ColorEngine.sampleFilmBase(source, at: point)
                        studio.adjust.negative = true
                        studio.mode = 0
                      } catch {
                        studio.error = tr(
                          "Hãy chọn vùng nền phim giữa hai khung.",
                          "Select the film base between two frames.")
                      }
                      return
                    }
                    let bounds = CGRect(x: 0, y: 0, width: w, height: h)
                    let rect = CGRect(
                      origin: point,
                      size: CGSize(
                        width: value.translation.width / factor,
                        height: value.translation.height / factor)
                    ).standardized.integral.intersection(bounds)
                    if rect.width < 8 || rect.height < 8 || rect.isNull {
                      if let i = studio.frames.firstIndex(where: { $0.rect.contains(point) }) {
                        studio.index = i
                      }
                    } else if action == 1 {
                      studio.addFrame(rect)
                      action = 0
                    } else {
                      studio.frames[studio.index].rect = rect
                    }
                  }
              )
              .frame(minWidth: geo.size.width, minHeight: geo.size.height)
          }
        }
      } else {
        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
      }
      Text(
        [
          tr(
            "Bấm để chọn khung. Kéo để vẽ lại khung đang chọn.",
            "Click to select a frame. Drag to redraw its crop."),
          tr("Kéo để thêm một khung vào cuối dải.", "Drag to add a frame at the end of the strip."),
          tr(
            "Bấm vào nền phim giữa hai khung, tránh lỗ răng và chữ.",
            "Click the film base between frames. Avoid sprocket holes and lettering."),
        ][action]
      )
      .font(.caption).foregroundStyle(.secondary)
    }
    .confirmationDialog(
      tr(
        "Khôi phục các khung ban đầu và bỏ mọi chỉnh sửa?",
        "Restore the original frames and discard all edits?"), isPresented: $reset,
      titleVisibility: .visible
    ) {
      Button(tr("Khôi phục cả dải", "Reset Entire Strip"), role: .destructive) {
        studio.restoreFrames()
      }
      Button(tr("Hủy", "Cancel"), role: .cancel) {}
    }
  }

  private func borders(_ factor: Double) -> some View {
    ZStack(alignment: .topLeading) {
      Color.clear
      ForEach(studio.frames.indices, id: \.self) { i in
        let rect = studio.frames[i].rect
        Rectangle().strokeBorder(
          studio.index == i ? amber : .white, lineWidth: studio.index == i ? 2 : 1
        )
        .frame(width: rect.width * factor, height: rect.height * factor)
        .overlay(alignment: .topLeading) {
          Text("\(i+1)").font(.caption2.bold()).padding(2).background(.black.opacity(0.7))
        }.offset(x: rect.minX * factor, y: rect.minY * factor)
      }
      if let drawn {
        Rectangle().stroke(.cyan, lineWidth: 2).frame(width: drawn.width, height: drawn.height)
          .offset(x: drawn.minX, y: drawn.minY)
      }
    }.allowsHitTesting(false)
  }
}

struct ProofView: View {
  let image: CGImage
  @State private var zoom = 1.0
  var body: some View {
    GeometryReader { geo in
      ScrollView([.horizontal, .vertical]) {
        picture(image).frame(width: geo.size.width * zoom, height: geo.size.height * zoom)
          .onTapGesture(count: 2) { zoom = zoom == 1 ? 2 : 1 }
      }
      .overlay(alignment: .bottomTrailing) {
        HStack {
          ForEach([1, 2, 4], id: \.self) { value in
            Button(value == 1 ? tr("Vừa", "Fit") : "\(value)×") { zoom = Double(value) }
              .foregroundStyle(zoom == Double(value) ? amber : .white)
          }
        }.buttonStyle(.plain).font(.caption.monospacedDigit()).padding(8)
          .background(.black.opacity(0.7), in: Capsule()).padding(8)
      }
    }
  }
}
