import SwiftUI
import UniformTypeIdentifiers

struct PassPanel: View {
  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var mode = PassMode.merge
  @State private var first: URL?
  @State private var second: URL?
  @State private var infrared: URL?
  @State private var preview: PassPreview?
  @State private var before = false
  @State private var detail = false
  @State private var markChanges = false
  @State private var failure: String?
  @State private var saving = false
  @State private var saved: URL?

  init(studio: Studio, first: URL? = nil, second: URL? = nil, mode: PassMode = .merge) {
    self.studio = studio
    _mode = State(initialValue: mode)
    _first = State(initialValue: first)
    _second = State(initialValue: mode == .merge ? second : nil)
    _infrared = State(initialValue: mode == .infrared ? second : nil)
  }

  private var selection: PassSelection? {
    guard let first, let other = mode == .merge ? second : infrared else { return nil }
    return PassSelection(first: first, other: other, mode: mode)
  }

  private var active: PassPreview? { preview?.selection == selection ? preview : nil }
  private var cleaning: Bool { mode == .infrared }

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
          ScrollView { controls.padding(20) }.scrollBounceBehavior(.basedOnSize)
          Divider()
          exportControls.padding(18)
        }.frame(width: 322)
      }
    }
    .frame(width: 920, height: 596)
    .background(Color(red: 0.138, green: 0.14, blue: 0.148))
    .preferredColorScheme(.dark).tint(.gray)
    .disabled(saving).interactiveDismissDisabled(saving)
    .task {
      guard first == nil, let source = studio.source else { return }
      let supported = await Task.detached { PassProcessor.compatible(source) }.value
      if supported && first == nil && !Task.isCancelled { first = source }
    }
    .task(id: request) { await refresh(request) }
  }

  @ViewBuilder private var proof: some View {
    if let active {
      VStack(spacing: 14) {
        HStack(spacing: 12) {
          Picker(tr("So sánh", "Compare"), selection: $before) {
            Text(tr("Bản gốc", "Original")).tag(true)
            Text(tr("Kết quả", "Result")).tag(false)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 194)
          Spacer()
          if cleaning {
            Toggle(tr("Vùng sửa", "Repairs"), isOn: $markChanges).disabled(detail || before)
          }
          Toggle(tr("Chi tiết", "Detail"), isOn: $detail).toggleStyle(.button)
        }
        let image = before ? active.original : active.processed
        picture(
          detail ? image.detail : (!before && markChanges ? active.repairs ?? image.fit : image.fit)
        )
        .accessibilityLabel(
          before ? tr("Ảnh gốc", "Original scan") : tr("Kết quả", "Processed scan")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        Text(detail ? active.detailLabel : tr("Toàn bộ bản quét", "Full scan"))
          .font(.caption).foregroundStyle(.secondary)
      }.padding(20)
    } else if selection != nil && failure == nil {
      ProgressView(
        cleaning
          ? tr("Đang dò bụi bằng IR", "Detecting IR defects")
          : tr("Đang căn và ghép", "Aligning and merging"))
    } else {
      VStack(spacing: 12) {
        Image(systemName: failure == nil ? "photo.stack" : "exclamationmark.triangle")
          .font(.largeTitle).foregroundStyle(amber)
        Text(failure ?? tr("Chọn hai tệp TIFF để xem kết quả.", "Select two TIFFs to preview."))
          .multilineTextAlignment(.center).frame(maxWidth: 360)
      }
    }
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 15) {
      Picker(tr("Chế độ", "Mode"), selection: $mode) {
        Text(tr("Ghép hai lần quét", "Merge Passes")).tag(PassMode.merge)
        Text(tr("Khử bụi IR", "Infrared Clean")).tag(PassMode.infrared)
      }.labelsHidden().pickerStyle(.segmented)
      fileField(tr("Bản gốc · RGB 16 bit", "Original · 16-bit RGB"), $first)
      if cleaning {
        fileField(tr("Kênh hồng ngoại · Xám 8/16 bit", "Infrared · 8/16-bit gray"), $infrared)
      } else {
        fileField(tr("Lần quét 2 · RGB 16 bit", "Second pass · 16-bit RGB"), $second)
      }
      Divider()
      Text(instructions).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if let active {
        Text(active.result.summary).monospacedDigit()
          .foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
      }
    }.font(.callout)
  }

  private var instructions: String {
    if cleaning {
      return tr(
        """
        Chọn kênh IR thật, đã căn khớp từng điểm ảnh với bản gốc. Bụi phải tối trên nền sáng. \
        Ứng dụng không thể xác nhận nguồn IR. Tránh phim đen trắng chứa bạc. \
        Kiểm tra vùng sửa trước khi lưu vì chi tiết ảnh có thể bị nhận nhầm là bụi.
        """,
        """
        Supply a real IR channel already aligned pixel for pixel, with dark dust on a light background. \
        Emulsion cannot verify IR origin. Avoid silver-based B&W film. \
        Inspect Repairs before saving in case fine details were mistaken for dust.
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
        if panel.runModal() == .OK, let file = panel.url { value.wrappedValue = file }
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
              studio.openWhenReady(saved)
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
        ).frame(maxWidth: .infinity).foregroundStyle(.black)
      }.buttonStyle(.borderedProminent).tint(amber).controlSize(.large)
        .disabled(active == nil || (cleaning && active?.result.count == 0))
    }
  }

  private func refresh(_ request: PassSelection?) async {
    failure = nil
    preview = nil
    saved = nil
    before = false
    detail = false
    markChanges = false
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
    panel.nameFieldStringValue = base + (cleaning ? "-IR.tif" : "-Merged.tif")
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
