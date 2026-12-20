import SwiftUI
import UniformTypeIdentifiers

private enum PassLayer {
  case original, merged, result, infrared, repairs

  static func initial(for mode: PassMode) -> Self {
    mode.usesInfrared ? .repairs : .result
  }

  var title: String {
    switch self {
    case .original: tr("Bản gốc", "Original")
    case .merged: tr("Đã ghép", "Merged")
    case .result: tr("Kết quả", "Result")
    case .infrared: tr("Kênh IR", "IR Channel")
    case .repairs: tr("Vùng sửa", "Repairs")
    }
  }

  func views(_ proof: PassPreview) -> PassPreview.Views {
    switch self {
    case .original: proof.original
    case .merged: proof.merged ?? proof.processed
    case .result: proof.processed
    case .infrared: proof.infrared ?? proof.processed
    case .repairs: proof.repairs ?? proof.processed
    }
  }
}

struct PassPanel: View {
  let studio: Studio
  private let fullBorderSource: URL?
  @Environment(\.dismiss) private var dismiss
  @State private var mode = PassMode.merge
  @State private var first: URL?
  @State private var second: URL?
  @State private var infrared: URL?
  @State private var preview: PassPreview?
  @State private var layer: PassLayer
  @State private var detail = false
  @State private var settings = InfraredSettings()
  @State private var failure: String?
  @State private var saving = false
  @State private var saved: URL?

  init(
    studio: Studio, first: URL? = nil, second: URL? = nil, mode: PassMode = .merge,
    fullBorder: Bool = false, infrared: URL? = nil
  ) {
    self.studio = studio
    fullBorderSource = fullBorder ? first : nil
    _mode = State(initialValue: mode)
    _layer = State(initialValue: PassLayer.initial(for: mode))
    _first = State(initialValue: first)
    _second = State(initialValue: mode.mergesRGB ? second : nil)
    _infrared = State(initialValue: mode == .infrared ? second : infrared)
  }

  private var selection: PassSelection? {
    guard let first, let other = mode.mergesRGB ? second : infrared,
      mode != .combined || infrared != nil
    else { return nil }
    return PassSelection(
      first: first, other: other, mode: mode, settings: cleaning ? settings : .init(),
      infrared: mode == .combined ? infrared : nil)
  }

  private var active: PassPreview? { preview?.selection == selection ? preview : nil }
  private var cleaning: Bool { mode.usesInfrared }

  var body: some View {
    let request = selection
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Label(tr("Xử lý bản quét", "Process Scans"), systemImage: "square.stack.3d.up")
          .font(.headline)
        Spacer()
        Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(.horizontal, 20).padding(.vertical, 15)
      Divider()
      HStack(spacing: 0) {
        proof.frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(white: 0.068))
        Divider()
        VStack(spacing: 0) {
          ScrollView { controls.padding(.horizontal, 20).padding(.vertical, cleaning ? 12 : 20) }
            .scrollBounceBehavior(.basedOnSize)
          Divider()
          exportControls.padding(18)
        }.frame(width: 322)
      }
    }
    .frame(width: 920, height: 640)
    .background(Color(red: 0.138, green: 0.14, blue: 0.148))
    .preferredColorScheme(.dark).tint(.gray)
    .disabled(saving).interactiveDismissDisabled(saving)
    .task {
      guard first == nil, let source = studio.source else { return }
      let supported = await Task.detached { PassProcessor.compatible(source) }.value
      if supported && first == nil && !Task.isCancelled { first = source }
    }
    .task(id: request) { await refresh(request) }
    .onChange(of: mode) {
      layer = .initial(for: mode)
      detail = false
    }
  }

  @ViewBuilder private var proof: some View {
    if let active {
      VStack(spacing: 14) {
        HStack(spacing: 12) {
          Picker(tr("So sánh", "Compare"), selection: $layer) {
            Text(PassLayer.original.title).tag(PassLayer.original)
            if mode == .combined { Text(PassLayer.merged.title).tag(PassLayer.merged) }
            Text(PassLayer.result.title).tag(PassLayer.result)
            if cleaning {
              Text(PassLayer.infrared.title).tag(PassLayer.infrared)
              Text(PassLayer.repairs.title).tag(PassLayer.repairs)
            }
          }.labelsHidden().pickerStyle(.segmented).frame(
            width: mode == .combined ? 452 : cleaning ? 392 : 194)
          Spacer()
          Toggle(tr("Chi tiết", "Detail"), isOn: $detail).toggleStyle(.button)
        }
        let image = layer.views(active)
        picture(detail ? image.detail : image.fit)
          .accessibilityLabel(layer.title)
          .overlay {
            if !detail, layer == .repairs, let point = active.firstRepair {
              repairTarget(point)
            }
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        HStack {
          Text(detail ? active.detailLabel : tr("Toàn bộ bản quét", "Full scan"))
          if layer == .repairs {
            Spacer()
            Label {
              Text(tr("Điểm đã sửa", "Repaired"))
            } icon: {
              Circle().fill(Color(red: 1, green: 0.008, blue: 0.64)).frame(width: 9, height: 9)
            }
            if settings.protectEdges {
              Text(tr("Vùng tối được bảo vệ", "Dimmed areas protected"))
            }
          }
        }.font(.caption).foregroundStyle(.secondary)
      }.padding(20)
    } else if selection != nil && failure == nil {
      ProgressView(progressText)
    } else {
      VStack(spacing: 12) {
        Image(systemName: failure == nil ? "photo.stack" : "exclamationmark.triangle")
          .font(.largeTitle).foregroundStyle(amber)
        Text(
          failure
            ?? (mode == .combined
              ? tr("Chọn hai bản RGB và một kênh IR.", "Select two RGB scans and one IR channel.")
              : tr("Chọn hai tệp TIFF để xem kết quả.", "Select two TIFFs to preview."))
        )
        .multilineTextAlignment(.center).frame(maxWidth: 360)
      }
    }
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: cleaning ? 8 : 15) {
      Picker(tr("Chế độ", "Mode"), selection: $mode) {
        Text(tr("Ghép", "Merge")).tag(PassMode.merge)
        Text(tr("Khử bụi IR", "IR Clean")).tag(PassMode.infrared)
        Text(tr("Ghép + IR", "Merge + IR")).tag(PassMode.combined)
      }.labelsHidden().pickerStyle(.segmented)
      fileField(tr("Bản gốc · RGB 16 bit", "Original · 16-bit RGB"), $first)
      if mode.mergesRGB {
        fileField(tr("Lần quét 2 · RGB 16 bit", "Second pass · 16-bit RGB"), $second)
      }
      if cleaning {
        fileField(tr("Kênh hồng ngoại · Xám 8/16 bit", "Infrared · 8/16-bit gray"), $infrared)
      }
      Divider()
      if let active {
        Text(active.result.summary).monospacedDigit()
          .foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
      }
      if cleaning { infraredControls }
      Text(instructions).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }.font(.callout)
  }

  private var infraredControls: some View {
    VStack(alignment: .leading, spacing: 8) {
      Picker(tr("Độ nhạy", "Sensitivity"), selection: $settings.sensitivity) {
        Text(tr("Thấp", "Low")).tag(InfraredSensitivity.low)
        Text(tr("Vừa", "Normal")).tag(InfraredSensitivity.normal)
        Text(tr("Cao", "High")).tag(InfraredSensitivity.high)
      }.pickerStyle(.segmented)
      Toggle(tr("Bảo vệ viền phim", "Protect film edges"), isOn: $settings.protectEdges)
      if let inspection = active?.result.inspection {
        let percent = "\(inspection.brightness)%"
        Text(tr("Độ sáng IR trung bình · \(percent)", "Mean IR brightness · \(percent)"))
          .monospacedDigit()
        switch inspection.region.kind {
        case .frames(let count):
          Text(tr("Chỉ sửa bên trong \(count) khung.", "Cleaning frame interiors only · \(count)"))
        case .center:
          Text(
            tr(
              "Chưa xác định được khung. Chỉ sửa ⅔ ở giữa mỗi chiều. Kiểm tra Vùng sửa.",
              "No frame boundaries found. Only the middle ⅔ of each axis is cleaned. Check Repairs."
            ))
        case .entire:
          Text(
            tr(
              "Chỉ dùng cho ảnh đã cắt viền, tránh làm mất chữ và lỗ răng.",
              "Use only on cropped scans to avoid changing edge codes or sprocket holes.")
          )
          .foregroundStyle(amber)
        }
      }
    }.fixedSize(horizontal: false, vertical: true)
  }

  private var progressText: String {
    switch mode {
    case .combined: tr("Đang ghép RGB và dò bụi", "Merging RGB and checking for dust")
    case .infrared: tr("Đang dò bụi bằng IR", "Detecting IR defects")
    case .merge: tr("Đang căn và ghép", "Aligning and merging")
    }
  }

  private var instructions: String {
    if mode == .combined {
      return tr(
        "IR phải khớp bản gốc. Kiểm tra Vùng sửa trước khi lưu. Tránh phim đen trắng chứa bạc.",
        "Align IR to the original. Check Repairs before saving. Avoid silver-based B&W film."
      )
    }
    if cleaning {
      return tr(
        """
        Dùng kênh IR thật, khớp từng điểm ảnh, bụi tối trên nền sáng. \
        Không thể xác minh nguồn IR. Tránh phim đen trắng chứa bạc. \
        Kiểm tra Vùng sửa trước khi lưu. Giảm độ nhạy nếu mất chi tiết.
        """,
        """
        Use a real, pixel-aligned IR scan with dark dust on a bright background. \
        IR origin cannot be verified. Avoid silver-based B&W film. \
        Check Repairs before saving. Lower sensitivity if detail is lost.
        """)
    }
    return tr(
      """
      Dùng hai lần phơi sáng khác nhau của cùng vùng phim, cùng kích thước và dpi. \
      Độ sáng TIFF trên máy quét không đồng nghĩa với thời gian phơi sáng. \
      Chỉ căn dịch chuyển nhỏ, tối đa 24 px. Không thể lấy lại chi tiết mất ở cả hai lần.
      """,
      """
      Use different exposures of the same area at identical dimensions and dpi. \
      Scanner TIFF brightness is separate from exposure time. \
      Only small shifts up to 24 px are aligned. Detail lost in both scans cannot be recovered.
      """)
  }

  private func fileField(_ title: String, _ value: Binding<URL?>) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).font(.headline)
      Button {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.tiff]
        panel.message = title
        if panel.runModal() == .OK, let file = panel.url, value.wrappedValue != file {
          settings.protectEdges = true
          detail = false
          layer = .initial(for: mode)
          value.wrappedValue = file
        }
      } label: {
        HStack {
          Image(systemName: "folder")
          Text(value.wrappedValue?.lastPathComponent ?? tr("Chọn TIFF…", "Choose TIFF…"))
            .lineLimit(1).truncationMode(.middle)
          Spacer()
        }
      }.controlSize(.large).help(value.wrappedValue?.path ?? title)
        .accessibilityLabel(title)
        .accessibilityValue(
          value.wrappedValue?.lastPathComponent ?? tr("Chưa chọn", "Not selected"))
    }
  }
}

extension PassPanel {
  private var exportControls: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let active {
        let image = active.result.image
        Text("\(image.width) × \(image.height) px · RGB 16 bit")
          .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
        if let failure {
          Text(failure).font(.callout).foregroundStyle(.red)
        } else if let saved {
          HStack {
            Button(tr("Mở TIFF", "Open TIFF")) {
              dismiss()
              if studio.scanning { studio.scanning = false }
              let original = active.selection.first
              let keepBorder =
                original == fullBorderSource
                || (original == studio.source && studio.adjust.fullBorder == true)
              studio.openWhenReady(saved, fullBorder: keepBorder)
            }.disabled(studio.pendingImage != nil)
            Spacer()
            Button(tr("Hiện trong Finder", "Show in Finder")) {
              NSWorkspace.shared.activateFileViewerSelecting([saved])
            }.buttonStyle(.link)
          }
        }
      }
      Button {
        save()
      } label: {
        Label(
          saving ? tr("Đang lưu…", "Saving…") : tr("Lưu TIFF mới…", "Save New TIFF…"),
          systemImage: "square.and.arrow.down"
        ).frame(maxWidth: .infinity)
      }.buttonStyle(.borderedProminent).tint(amber).controlSize(.large)
        .disabled(active?.result.canSave != true)
    }
  }

  private func refresh(_ request: PassSelection?) async {
    failure = nil
    preview = nil
    saved = nil
    guard let request else { return }
    do {
      let result = try await Emulsion.background { try PassPreview(request) }
      if !Task.isCancelled && selection == request { preview = result }
    } catch is CancellationError {
      return
    } catch {
      if !Task.isCancelled && selection == request { failure = error.localizedDescription }
    }
  }

  private func save() {
    guard let active else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.tiff]
    let base = active.selection.first.deletingPathExtension().lastPathComponent
    panel.nameFieldStringValue = base + mode.suffix
    panel.message = tr("Chọn tên tệp mới.", "Choose a new filename.")
    guard panel.runModal() == .OK, let file = panel.url else { return }
    failure = nil
    saved = nil
    saving = true
    Task {
      defer { saving = false }
      do {
        try await Emulsion.background { try active.write(to: file) }
        saved = file
      } catch CocoaError.fileWriteFileExists {
        failure = tr("Tệp đã tồn tại. Chọn tên mới.", "That file exists. Choose a new name.")
      } catch {
        failure = error.localizedDescription
      }
    }
  }
}

extension PassPanel {
  private func repairTarget(_ point: CGPoint) -> some View {
    GeometryReader { proxy in
      let label = tr("Phóng to điểm sửa đầu tiên", "Zoom to first repair")
      Button {
        detail = true
      } label: {
        Circle().stroke(.white, lineWidth: 1)
          .background(Circle().stroke(.black.opacity(0.75), lineWidth: 3))
          .frame(width: 20, height: 20).padding(4).contentShape(Circle())
      }
      .buttonStyle(.plain).help(label).accessibilityLabel(label)
      .position(x: proxy.size.width * point.x, y: proxy.size.height * point.y)
    }
  }
}
