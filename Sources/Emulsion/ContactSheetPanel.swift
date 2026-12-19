import SwiftUI
import UniformTypeIdentifiers

struct ContactSheetPanel: View {
  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var title = ""
  @State private var negative = false
  @State private var selected = false
  @State private var cached: (Selection, ContactSheet)?
  @State private var preview: (Request, CGImage)?
  @State private var failure: String?
  @State private var saving = false
  @State private var saved: URL?

  private struct Selection: Equatable {
    let source: UUID
    let indices: [Int]
    let negative: Bool
    let edits: [Adjust]
    let crops: [CGRect]
    let partial: [Bool]
  }
  private struct Request: Equatable {
    let selection: Selection
    let title: String
  }
  private var request: Request {
    let indices = selected ? studio.selectedIndices : Array(studio.frames.indices)
    let key = Selection(
      source: studio.id, indices: indices, negative: negative, edits: studio.edits,
      crops: studio.frames.map(\.rect), partial: studio.frames.map(\.partial))
    return Request(selection: key, title: String(title.prefix(128)))
  }
  private var ready: Bool { preview?.0 == request }

  var body: some View {
    let current = request
    VStack(spacing: 0) {
      HStack {
        Label(tr("Bảng ảnh", "Contact Sheet"), systemImage: "rectangle.grid.3x2")
          .font(.headline).foregroundStyle(amber)
        Spacer()
        Text(studio.source?.lastPathComponent ?? "")
          .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
        Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(18)
      Divider()
      HStack(spacing: 0) {
        proof.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.055))
        Divider()
        controls.frame(width: 238).padding(22)
      }
    }
    .frame(width: 875, height: 570)
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .task(id: current) { await refresh(current) }
  }

  private var proof: some View {
    ZStack {
      if let (previous, image) = preview, previous.selection == request.selection {
        picture(image).shadow(color: .black.opacity(0.42), radius: 12, y: 5)
          .padding(22)
          .accessibilityLabel(tr("Bản xem trước bảng ảnh", "Contact sheet preview"))
      }
      if !ready, failure == nil, preview?.0.selection != request.selection {
        ProgressView(tr("Đang ghép ảnh", "Preparing sheet"))
      }
    }
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(tr("Tiêu đề", "Title")).font(.headline)
      TextField(tr("Bảng ảnh", "Contact sheet"), text: $title).textFieldStyle(.roundedBorder)
      Divider()
      Text(tr("Bản in", "Print")).font(.headline)
      Picker(tr("Bản in", "Print"), selection: $negative) {
        Text(tr("Dương bản", "Positive")).tag(false)
        Text(tr("Âm bản", "Negative")).tag(true)
      }.labelsHidden().pickerStyle(.segmented)
      Text(description).font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      Divider()
      Text(tr("Khung ảnh", "Frames")).font(.headline)
      Picker(tr("Khung ảnh", "Frames"), selection: $selected) {
        Text(tr("Cả dải", "All") + " (\(studio.frames.count))").tag(false)
        Text(tr("Đã chọn", "Selected") + " (\(studio.selectedIndices.count))")
          .tag(true).disabled(studio.selectedIndices.isEmpty)
      }.labelsHidden().pickerStyle(.segmented)
      Spacer()
      if let failure {
        Text(failure).font(.callout).foregroundStyle(amber).lineLimit(3).textSelection(.enabled)
      } else if let saved {
        Button(tr("Hiện trong Finder", "Show in Finder"), systemImage: "folder") {
          NSWorkspace.shared.activateFileViewerSelecting([saved])
        }.buttonStyle(.link)
      }
      if let (_, image) = preview, ready {
        Text("\(image.width) × \(image.height) px   ·   sRGB")
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      }
      Button {
        save()
      } label: {
        Label(
          saving ? tr("Đang lưu…", "Saving…") : tr("Xuất JPEG…", "Export JPEG…"),
          systemImage: "square.and.arrow.up"
        ).frame(maxWidth: .infinity)
      }.buttonStyle(.borderedProminent).controlSize(.large).disabled(!ready)
    }
  }

  private var description: String {
    if !negative {
      return tr(
        "Giữ vùng cắt, chiều ảnh và màu đã chỉnh của từng khung.",
        "Includes each frame’s crop, orientation and color edits.")
    }
    if request.selection.indices.contains(where: {
      studio.edits.indices.contains($0) && !studio.edits[$0].negative
    }) {
      return tr(
        "Khung có dấu † là âm bản mô phỏng bằng cách đảo màu ảnh dương bản.",
        "Frames marked † are simulated negatives made by inverting a positive.")
    }
    return tr(
      "Giữ màu âm bản gốc, vùng cắt và chiều ảnh của từng khung.",
      "Keeps the film mask, crop and orientation of each frame.")
  }

  private func refresh(_ current: Request) async {
    failure = nil
    saved = nil
    let selection = current.selection
    do {
      let sheet: ContactSheet
      if let (key, previous) = cached, key == selection {
        sheet = previous
        try await Task.sleep(for: .milliseconds(120))
      } else {
        cached = nil
        preview = nil
        guard let strip = studio.strip else { throw CocoaError(.fileReadCorruptFile) }
        let frames = studio.frames
        sheet = try await Emulsion.background {
          try ContactSheet(
            strip: strip, frames: frames, edits: selection.edits, indices: selection.indices,
            negative: selection.negative)
        }
        try Task.checkCancellation()
        cached = (selection, sheet)
      }
      let image = try await Emulsion.background { try sheet.render(title: current.title) }
      guard !Task.isCancelled, current == request else { return }
      preview = (current, image)
    } catch is CancellationError {
      return
    } catch {
      if !Task.isCancelled { failure = error.localizedDescription }
    }
  }

  private func save() {
    guard ready, let (_, image) = preview else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.jpeg]
    panel.message = tr("Chọn tên tệp mới cho bảng ảnh.", "Choose a new filename for this sheet.")
    let name = studio.source?.deletingPathExtension().lastPathComponent ?? "Emulsion"
    panel.nameFieldStringValue =
      name + (negative ? "-Contact-Negative.jpg" : "-Contact-Positive.jpg")
    guard panel.runModal() == .OK, let file = panel.url else { return }
    saving = true
    saved = nil
    failure = nil
    Task {
      defer { saving = false }
      do {
        try await Emulsion.background { try ContactSheet.write(image, to: file) }
        saved = file
      } catch CocoaError.fileWriteFileExists {
        failure = tr("Tệp đã tồn tại. Hãy chọn tên mới.", "File already exists. Choose a new name.")
      } catch {
        failure = error.localizedDescription
      }
    }
  }
}
