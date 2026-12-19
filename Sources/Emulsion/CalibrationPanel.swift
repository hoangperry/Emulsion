import SwiftUI
import UniformTypeIdentifiers

struct CalibrationPanel: View {
  @Environment(\.dismiss) private var dismiss
  @State private var session: CalibrationSession
  @State private var confirmReset = false

  init(studio: Studio) {
    self.init(session: CalibrationSession(studio: studio))
  }

  init(session: CalibrationSession) {
    _session = State(initialValue: session)
  }

  private var studio: Studio { session.studio }

  private var mountName: String {
    switch session.mount {
    case .glass: "ANR · 8×10"
    case .anr: "ANR · TU"
    case .holder: tr("Khay V850", "V850 Holder")
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Label(tr("Hiệu chuẩn máy quét", "Scanner Calibration"), systemImage: "scope")
          .font(.headline)
        Text("GT-X900   /   " + mountName).font(.callout.monospaced()).foregroundStyle(.secondary)
        Spacer()
        Button(tr("Đóng", "Close")) { dismiss() }
          .keyboardShortcut(.cancelAction).disabled(studio.job != nil)
      }.padding(.horizontal, 18).frame(height: 48)
      Divider()
      HStack(spacing: 0) {
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            settings
            Divider()
            capture
            Divider()
            offline
          }.padding(16)
        }
        .scrollBounceBehavior(.basedOnSize).frame(width: 290).disabled(studio.job != nil)
        Divider()
        measurements
      }.frame(height: 468)
      Divider()
      footer.padding(.horizontal, 18).frame(height: 58)
    }
    .frame(width: 820)
    .background(Color(white: 0.115))
    .environment(\.colorScheme, .dark)
    .interactiveDismissDisabled(studio.job != nil)
    .confirmationDialog(
      tr("Xóa hiệu chuẩn đã lưu cho \(mountName)?", "Clear saved calibration for \(mountName)?"),
      isPresented: $confirmReset, titleVisibility: .visible
    ) {
      Button(tr("Khôi phục mặc định", "Restore Defaults"), role: .destructive) { session.reset() }
    }
  }

  private func heading(_ title: String) -> some View {
    Text(title).font(.caption.weight(.semibold)).tracking(1.1).foregroundStyle(.secondary)
      .accessibilityAddTraits(.isHeader)
  }

  private var settings: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack {
        heading(tr("THIẾT LẬP", "SETTINGS"))
        Spacer()
        if session.saved != nil {
          Button(tr("Đặt lại…", "Reset…")) { confirmReset = true }.controlSize(.small)
        }
      }
      Text(tr("Lấy nét", "Focus"))
      Picker(tr("Lấy nét", "Focus"), selection: $session.draft.focus) {
        ForEach(CalibrationRun.focusValues, id: \.self) { Text(String($0)).tag($0) }
      }.labelsHidden().pickerStyle(.segmented)
      HStack {
        Text(tr("Độ sáng TIFF", "TIFF Brightness"))
        Picker(tr("Độ sáng TIFF", "TIFF Brightness"), selection: $session.draft.brightness) {
          ForEach(CalibrationRun.brightnessValues, id: \.self) { Text(String($0)).tag($0) }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 125)
      }
      if session.mount == .holder {
        HStack {
          Text(tr("Nấc khay", "Holder notch"))
          Picker(tr("Nấc khay", "Holder notch"), selection: $session.draft.notch) {
            ForEach(0..<5, id: \.self) { Text(String($0)).tag(Optional($0)) }
          }.labelsHidden().pickerStyle(.segmented)
        }
        Text(tr("Chỉnh chân bằng tay · 0 cao, 4 thấp.", "Set feet by hand · 0 high, 4 low."))
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private var capture: some View {
    VStack(alignment: .leading, spacing: 8) {
      heading(tr("QUÉT THỬ · 2.400 DPI", "TEST SCANS · 2,400 DPI"))
      if let patch = session.patch {
        Text(
          String(
            format: "x %.1f  y %.1f  ·  %.1f × %.1f mm",
            patch.minX, patch.minY, patch.width, patch.height)
        )
        .font(.caption.monospaced())
        Text(
          tr(
            "Đo giữa vùng đã chọn. Giữ phim cố định. Chọn chi tiết có cả vùng sáng lẫn tối.",
            "Keep the film still. Include fine edges and light and dark areas in the center of the selection."
          ))
      } else {
        Text(
          tr(
            "Đóng bảng này và kéo một vùng có nhiều chi tiết (tối thiểu 2 × 2 mm) trên ảnh xem trước.",
            "Close this panel and select a detailed area at least 2 × 2 mm on the scan preview."
          )
        )
      }
      VStack(spacing: 6) {
        Button {
          session.scan(.focus)
        } label: {
          Label(tr("Quét 6 mức lấy nét", "Scan 6 Focus Settings"), systemImage: "viewfinder")
            .frame(maxWidth: .infinity)
        }
        Button {
          session.scan(.brightness)
        } label: {
          Label(tr("Quét 3 mức sáng TIFF", "Scan 3 TIFF Brightness Levels"), systemImage: "sun.max")
            .frame(maxWidth: .infinity)
        }
      }.disabled(session.patch == nil)
      Text(
        tr(
          "Mỗi lần thử sẽ thay bảng kết quả. TIFF thử sẽ bị xóa.",
          "Each test replaces this table. Test scans are temporary.")
      ).font(.caption).foregroundStyle(.secondary)
      if studio.releaseMonitor {
        Text(tr("Máy sẽ thoát Epson Scanner Monitor.", "Epson Scanner Monitor will quit."))
          .font(.caption).foregroundStyle(amber)
      }
    }.font(.callout).fixedSize(horizontal: false, vertical: true)
  }

  private var offline: some View {
    VStack(alignment: .leading, spacing: 8) {
      heading(tr("ĐO NGOẠI TUYẾN", "OFFLINE INSPECTION"))
      HStack {
        Button(tr("Chọn TIFF…", "Choose TIFFs…")) {
          let panel = NSOpenPanel()
          panel.allowedContentTypes = [.tiff]
          panel.allowsMultipleSelection = true
          if panel.runModal() == .OK { session.inspect(panel.urls) }
        }
        if let source = studio.source, ["tif", "tiff"].contains(source.pathExtension.lowercased()) {
          Button(tr("Ảnh đang mở", "Current TIFF")) { session.inspect([source]) }
            .help(source.lastPathComponent)
        }
      }
    }
  }

  private var measurements: some View {
    VStack(alignment: .leading, spacing: 10) {
      heading(tr("SO SÁNH", "COMPARISON"))
      if session.samples.indices.contains(session.selected) {
        CalibrationResults(session: session)
      } else {
        Spacer()
        VStack(spacing: 12) {
          Image(systemName: "square.grid.3x3").font(.system(size: 34)).foregroundStyle(amber)
          Text(tr("Bản đồ độ nét", "Sharpness map")).font(.title3.weight(.medium))
          Text(
            tr(
              "Quét thử hoặc chọn tối đa 12 TIFF để so sánh độ nét và dải sáng. Dùng cùng vùng phim và độ phân giải.",
              "Scan or compare up to 12 TIFFs for sharpness and tonal range. Match the film area and dpi."
            )
          ).foregroundStyle(.secondary).frame(width: 340).lineSpacing(3)
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity)
        Spacer()
      }
    }
    .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color(white: 0.065))
  }

  @ViewBuilder private var footer: some View {
    if let job = studio.job {
      HStack(spacing: 14) {
        ProgressView().controlSize(.small)
        Text(studio.status).lineLimit(1).truncationMode(.middle).monospacedDigit()
        Spacer()
        ProgressView(value: Double(session.samples.count), total: Double(max(1, session.total)))
          .frame(width: 130)
        Button(tr("Hủy", "Cancel")) { job.cancel() }
      }
    } else {
      HStack {
        if let error = studio.error {
          Text(error).foregroundStyle(amber).lineLimit(3).textSelection(.enabled).help(error)
        } else if session.cancelled {
          Text(tr("Đã hủy. Giữ kết quả đã đo.", "Cancelled. Completed results kept."))
        } else {
          Text(
            tr(
              "Lưu để dùng lại khi chọn \(mountName) trên GT-X900.",
              "Save to reuse these settings with \(mountName) on the GT-X900.")
          ).foregroundStyle(.secondary)
        }
        Spacer()
        Button(tr("Áp dụng", "Apply")) { apply(save: false) }
        Button(tr("Áp dụng và lưu", "Apply & Save")) { apply(save: true) }
          .buttonStyle(.borderedProminent)
      }.font(.callout)
    }
  }

  private func apply(save: Bool) {
    session.apply(save: save)
    if studio.error == nil { dismiss() }
  }
}
