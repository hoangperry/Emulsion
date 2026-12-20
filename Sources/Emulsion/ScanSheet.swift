import SwiftUI

struct ScanSheet: View {
  @Bindable var studio: Studio
  @State private var calibration = false
  @State private var contacts = false

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Label(tr("Quét phim", "Scan Film"), systemImage: "scanner")
          .font(.headline)
        Divider().frame(height: 15)
        Text("EPSON GT-X900  /  V700")
          .font(.caption.monospaced()).tracking(0.6).foregroundStyle(.secondary)
        Spacer()
        ScannerAssistButton(studio: studio)
        Button(tr("Hiệu chuẩn…", "Calibrate…"), systemImage: "scope") { calibration = true }
        Button(tr("Bảng ảnh…", "Proof Sheet…"), systemImage: "film.stack") { contacts = true }
          .disabled(studio.previewRaster == nil)
        Button(tr("Đóng", "Close")) { studio.scanning = false }
          .keyboardShortcut(.cancelAction)
      }
      .padding(.horizontal, 20).frame(height: 52)
      Divider()
      HStack(spacing: 0) {
        previewPane
        Divider()
        ScanControls(studio: studio)
      }
      .frame(height: 520)
      Divider()
      scanStatus
    }
    .frame(width: 742)
    .background(Color(white: 0.115))
    .disabled(studio.job != nil)
    .overlay { Busy(studio: studio) }
    .interactiveDismissDisabled(studio.job != nil)
    .sheet(isPresented: $calibration) { CalibrationPanel(studio: studio) }
    .sheet(isPresented: $contacts) { PreviewPanel(studio: studio) }
    .sheet(item: $studio.scanPair) { pair in
      PassPanel(
        studio: studio, first: pair.first, second: pair.second, mode: pair.mode,
        fullBorder: pair.fullBorder, infrared: pair.infrared)
    }
  }

  private var previewPane: some View {
    VStack(spacing: 0) {
      HStack {
        Text(tr("CÁCH ĐẶT PHIM", "FILM MOUNT"))
          .font(.caption.weight(.semibold)).tracking(1)
        Spacer()
        Text(
          studio.mount.source + " · " + tr("Lấy nét", "Focus")
            + " \(studio.calibrationFocus ?? studio.mount.focus)"
        )
        .font(.caption.monospaced()).foregroundStyle(.secondary)
      }
      .padding(.bottom, 9)
      Picker(tr("Cách đặt phim", "Film Mount"), selection: $studio.mount) {
        Text(studio.filmFormat.isSheet ? tr("Mặt kính", "Glass") : "ANR · 8×10").tag(
          ScanMount.glass)
        Text("ANR · TU").tag(ScanMount.anr)
        Text(
          studio.filmFormat.is35mm ? tr("Khay V850", "V850 Holder") : tr("Khay phim", "Film Holder")
        ).tag(ScanMount.holder)
      }
      .labelsHidden().pickerStyle(.segmented).disabled(studio.filmFormat == .eightTen)
      ZStack {
        if let image = studio.board {
          bed(image)
        } else {
          mountingGuide
        }
      }
      .frame(width: 316, height: 390)
      .padding(.vertical, 11)
      Text(borderClipped ? FullBorderScan.clippedHint : mountHint)
        .font(.callout).foregroundStyle(borderClipped ? amber : Color.secondary)
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    .padding(.horizontal, 20)
    .frame(width: 386, height: 520)
    .background(Color(white: 0.055))
  }

  private var borderClipped: Bool {
    guard studio.scanFullBorder else { return false }
    if studio.fullBorderScan(for: studio.region)?.truncated == true { return true }
    return studio.candidates.count > 1
      && studio.candidates.contains { studio.fullBorderScan(for: $0)?.truncated == true }
  }

  private var mountingGuide: some View {
    VStack(spacing: 10) {
      ScanDiagram(mount: studio.mount, format: studio.filmFormat)
        .frame(height: 138).padding(.bottom, 10).accessibilityHidden(true)
      Text(
        studio.filmFormat.is35mm
          ? (studio.mount == .holder
            ? tr("Lắp phim vào khay V850", "Load the film in the V850 holder")
            : tr("Căn phim dưới kính ANR", "Align the film under the ANR glass"))
          : studio.filmFormat.title
      )
      .font(.system(size: 15, weight: .medium))
      Text(
        tr(
          "Chừa vùng hiệu chuẩn.\nĐóng Epson Scan 2 trước khi quét.",
          "Keep the calibration area clear.\nQuit Epson Scan 2 before scanning.")
      )
      .font(.callout).lineSpacing(3).foregroundStyle(.secondary)
    }
    .multilineTextAlignment(.center)
  }

  private var mountHint: String {
    if studio.filmFormat == .eightTen {
      return tr(
        "Dùng tấm hướng dẫn đặt phim 8×10. Chừa khe hiệu chuẩn.",
        "Use the 8×10 film area guide. Keep the calibration strip clear.")
    }
    if !studio.filmFormat.is35mm {
      return tr(
        "Kiểm tra đủ bốn góc trước khi quét TIFF.",
        "Check all four corners before scanning the TIFF.")
    }
    let notch = studio.calibrationNotch ?? 2
    return switch studio.mount {
    case .anr:
      tr(
        "Căn phim giữa vùng quét hẹp và kiểm tra hai đầu.",
        "Center the film in the narrow area. Check both ends.")
    case .holder:
      tr(
        "Chỉnh chân khay bằng tay về nấc \(notch).",
        "Set the holder feet to notch \(notch) by hand.")
    case .glass:
      tr("Nếu phim được kê cao, thử ANR · TU.", "For raised film, try ANR · TU.")
    }
  }

  private var scanStatus: some View {
    VStack(alignment: .leading, spacing: 9) {
      ResumeScanButton(studio: studio)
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
          tr(
            "Thoát Epson Scanner Monitor và để tắt", "Quit Epson Scanner Monitor and leave it off"),
          isOn: $studio.releaseMonitor)
      }
      if let error = studio.error {
        Text(error).foregroundStyle(amber).textSelection(.enabled).lineLimit(3)
      }
      HStack {
        Text(
          (Scanner.bundledScanner == nil
            ? tr("Trình quét ngoài · ", "External scanner helper · ")
            : tr("Trình quét tích hợp · ", "Built-in scanner helper · "))
            + Scanner.nativeArchitecture)
        Spacer()
        if studio.error == nil && !studio.elapsed.isEmpty {
          Text(tr("Lượt gần nhất · ", "Last scan · ") + studio.elapsed)
        }
      }
      .font(.caption.monospaced()).foregroundStyle(.secondary)
    }
    .padding(.vertical, 12).padding(.horizontal, 20)
    .background(Color(white: 0.095))
  }

  private func bed(_ image: CGImage) -> some View {
    let area = studio.scanArea(for: studio.region)
    let factor = min(308 / Double(image.width), 380 / Double(image.height))
    let scale = factor * Double(studio.boardDPI) / 25.4
    let size = CGSize(width: Double(image.width) * factor, height: Double(image.height) * factor)
    return picture(image).frame(width: size.width, height: size.height)
      .overlay(alignment: .topLeading) {
        ZStack(alignment: .topLeading) {
          Color.clear
          ForEach(studio.candidates.indices, id: \.self) { i in
            let rect = studio.scanArea(for: studio.candidates[i])
            Rectangle().stroke(.cyan, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
              .frame(width: rect.width * scale, height: rect.height * scale)
              .offset(x: rect.minX * scale, y: rect.minY * scale)
          }
          Rectangle().stroke(amber, lineWidth: 2)
            .frame(width: area.width * scale, height: area.height * scale)
            .offset(x: area.minX * scale, y: area.minY * scale)
        }
      }.contentShape(Rectangle()).gesture(
        DragGesture(minimumDistance: 2).onChanged { drag in
          let rect = CGRect(origin: drag.startLocation, size: drag.translation).standardized
            .intersection(CGRect(origin: .zero, size: size))
          let area = rect.applying(.init(scaleX: 1 / scale, y: 1 / scale))
            .intersection(CGRect(origin: .zero, size: studio.mount.bedSize))
          if !area.isEmpty { studio.region = area }
        }
      )
      .simultaneousGesture(
        SpatialTapGesture().onEnded { tap in
          guard studio.filmFormat != .standard else { return }
          let point = CGPoint(x: tap.location.x / scale, y: tap.location.y / scale)
          let landscape = studio.region.width > studio.region.height
          if let frame = studio.filmFormat.frameArea(
            near: point, mount: studio.mount, landscape: landscape)
          {
            studio.region = frame
          }
        })
  }
}

private struct ScanDiagram: View {
  let mount: ScanMount
  let format: FilmFormat

  var body: some View {
    let size = mount.bedSize
    ZStack {
      RoundedRectangle(cornerRadius: 7)
        .fill(.white.opacity(0.035))
        .stroke(.white.opacity(0.35), lineWidth: 1)
      RoundedRectangle(cornerRadius: 2)
        .stroke(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        .padding(8)
      VStack(spacing: 11) {
        Rectangle().fill(.white.opacity(0.52)).frame(height: 4)
        if format == .standard {
          HStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { _ in
              VStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { _ in
                  Rectangle().fill(.white.opacity(0.18)).frame(width: 14, height: 19)
                }
              }
              .padding(.horizontal, 3).padding(.vertical, 2)
              .overlay(Rectangle().stroke(.white.opacity(0.6)))
            }
          }
          .padding(4)
          .background(.white.opacity(mount == .holder ? 0.16 : 0))
        } else {
          Rectangle().fill(amber.opacity(0.14))
            .overlay(Rectangle().strokeBorder(amber.opacity(0.9)))
            .aspectRatio(format.aperture.height / format.aperture.width, contentMode: .fit)
            .padding(.bottom, 12)
        }
      }
      .padding(.horizontal, 14)
    }
    .aspectRatio(size.width / size.height, contentMode: .fit)
  }
}
