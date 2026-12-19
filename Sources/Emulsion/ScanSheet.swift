import SwiftUI

struct ScanSheet: View {
  @Bindable var studio: Studio

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("EPSON   /   GT-X900     V700", systemImage: "scanner").font(.headline).tracking(1)
        Spacer()
        Picker(tr("Cách đặt phim", "Film Mount"), selection: $studio.mount) {
          Text("ANR · 8×10").tag(ScanMount.glass)
          Text("ANR · TU").tag(ScanMount.anr)
          Text(tr("Khay V850", "V850 Holder")).tag(ScanMount.holder)
        }
        .labelsHidden().pickerStyle(.segmented).frame(width: 308)
        Spacer()
        Button(tr("Đóng", "Close")) { studio.scanning = false }.keyboardShortcut(.cancelAction)
      }
      Divider()
      HStack(spacing: 24) {
        previewPane
        VStack(alignment: .leading, spacing: 10) {
          heading(tr("01    XEM TRƯỚC", "01    PREVIEW"))
          Picker(tr("Xem trước", "Preview"), selection: $studio.previewDPI) {
            Text(tr("Nhanh · 75", "Quick · 75")).tag(75)
            Text(tr("Chi tiết · 150", "Detailed · 150")).tag(150)
          }.labelsHidden().pickerStyle(.segmented)
          Button(tr("Quét xem trước", "Scan Preview")) { studio.capture(preview: true) }
          regionControls
          captureControls
        }.frame(width: 286)
      }
      scanStatus
    }.padding(24).disabled(studio.job != nil).overlay { Busy(studio: studio) }
      .interactiveDismissDisabled(studio.job != nil)
  }

  private func heading(_ title: String) -> some View {
    Text(title).font(.caption.bold()).tracking(1).foregroundStyle(amber)
  }

  private var previewPane: some View {
    VStack(spacing: 8) {
      ZStack {
        Color(white: 0.055)
        if let image = studio.board {
          bed(image)
        } else {
          VStack(spacing: 14) {
            Image(systemName: "film.stack").font(.system(size: 38)).foregroundStyle(amber)
            Text(
              studio.mount == .holder
                ? tr("Lắp phim vào khay V850", "Load the film in the V850 holder")
                : tr("Căn phim dưới kính ANR", "Align the film under the ANR glass"))
            Text(
              tr(
                "Chừa vùng hiệu chuẩn.\nĐóng Epson Scan 2 trước khi quét.",
                "Keep the calibration area clear.\nQuit Epson Scan 2 before scanning.")
            )
            .multilineTextAlignment(.center).foregroundStyle(.secondary)
          }
        }
      }.frame(width: 316, height: 390)
      Text(studio.mount.source + "  ·  " + tr("Lấy nét", "Focus") + " \(studio.mount.focus)")
        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      if studio.mount == .anr {
        Text(
          tr(
            "Căn phim giữa vùng quét hẹp và kiểm tra hai đầu.",
            "Center the film in the narrow area. Check both ends.")
        ).font(.caption).foregroundStyle(amber)
      } else if studio.mount == .holder {
        Text(
          tr(
            "Chỉnh chân khay bằng tay về nấc 2 (giữa).",
            "Set the holder feet to notch 2 (middle) by hand.")
        ).font(.caption).foregroundStyle(amber)
      } else {
        Text(
          tr(
            "Nếu phim được kê cao, thử ANR · TU.",
            "For raised film, try ANR · TU.")
        ).font(.caption).foregroundStyle(amber)
      }
    }
  }

  @ViewBuilder private var regionControls: some View {
    heading(tr("02    VÙNG PHIM", "02    SCAN AREA"))
    let count = studio.candidates.count
    if count > 0 {
      Menu(tr("Vùng tự nhận · \(count) dải", "Detected Strips · \(count)")) {
        ForEach(studio.candidates.indices, id: \.self) { i in
          Button(tr("Dải \(i+1)", "Strip \(i+1)")) { studio.region = studio.candidates[i] }
        }
      }
    }
    if !studio.region.isEmpty {
      Text(
        String(
          format: "x %.1f   y %.1f   ·   %.1f × %.1f mm", studio.region.minX, studio.region.minY,
          studio.region.width, studio.region.height)
      )
      .font(.caption.monospacedDigit())
    }
    HStack {
      Button(tr("Nhớ vùng", "Save Area")) { studio.rememberArea() }
        .disabled(!studio.mount.contains(studio.region))
      Button(tr("Dùng vùng đã lưu", "Use Saved Area")) {
        if let old = studio.remembered { studio.region = old }
      }.disabled(studio.remembered == nil)
    }.controlSize(.small)
    Text(
      tr(
        "Kéo trên ảnh xem trước để sửa vùng. Chỉ dùng vùng đã lưu khi phim chưa dịch chuyển.",
        "Drag on the preview to adjust the area. Reuse the saved area only if the film hasn’t moved."
      )
    )
    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var captureControls: some View {
    heading(tr("03    QUÉT RGB 48-BIT", "03    48-BIT RGB SCAN"))
    Picker(tr("Độ phân giải", "Resolution"), selection: $studio.dpi) {
      ForEach([600, 1200, 2400, 3200], id: \.self) { Text("\($0) dpi").tag($0) }
    }
    HStack {
      Text(tr("Độ sáng TIFF", "TIFF Brightness"))
      Picker(
        tr("Độ sáng máy khi quét TIFF", "Scanner Brightness for TIFF"),
        selection: $studio.scanBrightness
      ) {
        Text(tr("Gốc", "Default")).tag(0)
        Text("−1").tag(-1)
        Text("−2").tag(-2)
      }.labelsHidden().pickerStyle(.segmented)
    }
    .help(
      tr(
        "Chỉ áp dụng khi quét TIFF. Thử giảm một nấc nếu nền phim bị bão hòa.",
        "Applies to TIFF scans only. Reduce by one step if the film base clips."))
    if studio.scanBrightness == -2 {
      Text(
        tr(
          "Mức −2 có thể mất chi tiết ở vùng phim đậm. Nên thử −1 trước.",
          "At −2, dense areas may lose detail. Try −1 first.")
      ).font(.caption).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
    }
    let fits = ScanArea.fits(studio.region, dpi: studio.dpi, mount: studio.mount)
    if !studio.region.isEmpty && !fits {
      Text(tr("Thu nhỏ vùng hoặc giảm dpi.", "Reduce the area or resolution."))
        .font(.caption).foregroundStyle(amber)
    } else if fits {
      Text(String(format: "≈ %.1f MP   ·   %.0f MB", megapixels, megapixels * 6))
        .font(.caption.monospacedDigit())
    }
    HStack {
      Button(tr("Quét TIFF", "Scan TIFF")) { studio.capture(preview: false) }
        .buttonStyle(.borderedProminent).disabled(!fits)
      let count = studio.candidates.count
      if count > 1 {
        Button(tr("Quét \(count) dải tự nhận", "Scan \(count) Detected Strips")) {
          studio.capture(preview: false, batch: true)
        }
        .disabled(
          !studio.candidates.allSatisfy { ScanArea.fits($0, dpi: studio.dpi, mount: studio.mount) }
        )
        .help(
          tr(
            "Lưu từng TIFF riêng, mở dải đầu tiên. Không dùng vùng kéo tay.",
            "Save each detected strip separately and open the first. Ignore the manual selection."))
      }
    }
  }

  @ViewBuilder private var scanStatus: some View {
    if studio.previewClipped {
      Label(
        tr(
          "Kênh đỏ chạm trần khi xem trước. Kiểm tra khe hiệu chuẩn hoặc giảm độ sáng TIFF.",
          "Red clips in the preview. Check the calibration area or reduce TIFF brightness."),
        systemImage: "exclamationmark.triangle"
      )
      .font(.callout).foregroundStyle(amber)
    }
    if studio.monitor != nil {
      Toggle(
        tr("Thoát Epson Scanner Monitor và để tắt", "Quit Epson Scanner Monitor and leave it off"),
        isOn: $studio.releaseMonitor)
    }
    Text(
      tr("Emulsion và scanimage · ", "Emulsion and scanimage · ") + Scanner.nativeArchitecture
        + " native"
    )
    .font(.caption).foregroundStyle(.secondary)
    if let error = studio.error {
      Text(error).foregroundStyle(amber).textSelection(.enabled).lineLimit(3)
    } else if !studio.elapsed.isEmpty {
      Text(tr("Lượt gần nhất · ", "Last scan · ") + studio.elapsed)
        .font(.caption).foregroundStyle(.secondary)
    }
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
          let area = rect.applying(.init(scaleX: 1 / scale, y: 1 / scale))
            .intersection(CGRect(origin: .zero, size: studio.mount.bedSize))
          if !area.isEmpty { studio.region = area }
        })
  }
}
