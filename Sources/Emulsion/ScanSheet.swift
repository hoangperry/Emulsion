import SwiftUI

struct ScanSheet: View {
  @Bindable var studio: Studio

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Label("EPSON   /   GT-X900     V700", systemImage: "scanner").font(.headline).tracking(1)
        Spacer()
        Button("Đóng") { studio.scanning = false }.keyboardShortcut(.cancelAction)
      }
      Divider()
      HStack(spacing: 24) {
        ZStack {
          Color(white: 0.055)
          if let image = studio.board {
            bed(image)
          } else {
            VStack(spacing: 14) {
              Image(systemName: "film.stack").font(.system(size: 38)).foregroundStyle(amber)
              Text("Đặt phim lên kính ANR")
              Text("Chừa vùng hiệu chuẩn.\nĐóng Epson Scan 2 trước khi quét.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
          }
        }.frame(width: 316, height: 390)
        VStack(alignment: .leading, spacing: 12) {
          Text("01    XEM TRƯỚC").font(.caption.bold()).tracking(1).foregroundStyle(amber)
          Picker("Xem trước", selection: $studio.previewDPI) {
            Text("Nhanh · 75").tag(75)
            Text("Chi tiết · 150").tag(150)
          }.labelsHidden().pickerStyle(.segmented)
          Button("Quét xem trước") { studio.capture(preview: true) }
          Text("02    VÙNG PHIM").font(.caption.bold()).tracking(1).foregroundStyle(amber)
          if !studio.candidates.isEmpty {
            Menu("Vùng tự nhận · \(studio.candidates.count) dải") {
              ForEach(studio.candidates.indices, id: \.self) { i in
                Button("Dải \(i+1)") { studio.region = studio.candidates[i] }
              }
            }
          }
          if !studio.region.isEmpty {
            Text(
              String(
                format: "x %.1f   y %.1f   ·   %.1f × %.1f mm", studio.region.minX,
                studio.region.minY,
                studio.region.width, studio.region.height)
            )
            .font(.caption.monospacedDigit())
          }
          HStack {
            Button("Nhớ vùng") { studio.rememberArea() }.disabled(studio.region.isEmpty)
            Button("Dùng vùng đã lưu") { if let old = studio.remembered { studio.region = old } }
              .disabled(
                studio.remembered == nil)
          }.controlSize(.small)
          Text(
            "Kéo trên bản xem trước để sửa vùng. Khi phim vẫn ở đúng vị trí, dùng vùng đã lưu để bỏ qua lượt xem trước."
          )
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          Text("03    QUÉT RGB 48-BIT").font(.caption.bold()).tracking(1).foregroundStyle(amber)
          Picker("Độ phân giải", selection: $studio.dpi) {
            ForEach([600, 1200, 2400, 3200], id: \.self) { Text("\($0) dpi").tag($0) }
          }
          HStack {
            Text("Độ sáng TIFF")
            Picker("Độ sáng máy khi quét TIFF", selection: $studio.scanBrightness) {
              Text("Gốc").tag(0)
              Text("−1").tag(-1)
              Text("−2").tag(-2)
            }.labelsHidden().pickerStyle(.segmented)
          }
          .help("Chỉ áp dụng khi quét TIFF. Thử giảm một nấc nếu nền phim bị bão hòa.")
          if studio.scanBrightness == -2 {
            Text("Mức −2 có thể mất chi tiết ở vùng phim đậm. Nên thử −1 trước.")
              .font(.caption).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
          }
          let fits = ScanArea.fits(studio.region, dpi: studio.dpi)
          if !studio.region.isEmpty && !fits {
            Text("Thu nhỏ vùng hoặc giảm dpi.").font(.caption).foregroundStyle(amber)
          } else if fits {
            Text(String(format: "≈ %.1f MP   ·   %.0f MB", megapixels, megapixels * 6)).font(
              .caption.monospacedDigit())
          }
          HStack {
            Button("Quét TIFF") { studio.capture(preview: false) }.buttonStyle(.borderedProminent)
              .disabled(!fits)
            if studio.candidates.count > 1 {
              Button("Quét \(studio.candidates.count) dải tự nhận") {
                studio.capture(preview: false, batch: true)
              }
              .disabled(!studio.candidates.allSatisfy { ScanArea.fits($0, dpi: studio.dpi) })
              .help("Lưu từng TIFF riêng, mở dải đầu tiên. Không dùng vùng kéo tay.")
            }
          }
        }.frame(width: 286)
      }
      if studio.previewClipped {
        Label(
          "Kênh đỏ chạm trần khi xem trước. Kiểm tra khe hiệu chuẩn hoặc giảm độ sáng TIFF.",
          systemImage: "exclamationmark.triangle"
        )
        .font(.callout).foregroundStyle(amber)
      }
      if studio.monitor != nil {
        Toggle("Thoát Epson Scanner Monitor và để tắt", isOn: $studio.releaseMonitor)
      }
      Text("Emulsion và scanimage · " + Scanner.nativeArchitecture + " native")
        .font(.caption).foregroundStyle(.secondary)
      if let error = studio.error {
        Text(error).foregroundStyle(amber).textSelection(.enabled).lineLimit(3)
      } else if !studio.elapsed.isEmpty {
        Text("Lượt gần nhất · " + studio.elapsed).font(.caption).foregroundStyle(.secondary)
      }
    }.padding(24).disabled(studio.job != nil).overlay { Busy(studio: studio) }
      .interactiveDismissDisabled(
        studio.job != nil)
  }

  private var megapixels: Double {
    studio.region.width * studio.region.height * pow(Double(studio.dpi) / 25.4, 2) / 1_000_000
  }

  private func bed(_ image: CGImage) -> some View {
    let factor = min(308 / Double(image.width), 380 / Double(image.height))
    let scale = factor * Double(studio.boardDPI) / 25.4
    let size = CGSize(width: Double(image.width) * factor, height: Double(image.height) * factor)
    return picture(image).frame(width: size.width, height: size.height)
      .overlay(alignment: .topLeading) {
        ZStack(alignment: .topLeading) {
          Color.clear
          ForEach(studio.candidates.indices, id: \.self) { i in
            let rect = studio.candidates[i]
            Rectangle().stroke(.cyan, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
              .frame(width: rect.width * scale, height: rect.height * scale)
              .offset(x: rect.minX * scale, y: rect.minY * scale)
          }
          Rectangle().stroke(amber, lineWidth: 2)
            .frame(width: studio.region.width * scale, height: studio.region.height * scale)
            .offset(x: studio.region.minX * scale, y: studio.region.minY * scale)
        }
      }.contentShape(Rectangle()).gesture(
        DragGesture(minimumDistance: 2).onChanged { drag in
          let rect = CGRect(origin: drag.startLocation, size: drag.translation).standardized
            .intersection(CGRect(origin: .zero, size: size))
          if !rect.isEmpty { studio.region = rect.applying(.init(scaleX: 1 / scale, y: 1 / scale)) }
        })
  }
}
