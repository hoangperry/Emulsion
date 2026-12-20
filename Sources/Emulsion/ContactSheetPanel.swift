import SwiftUI
import UniformTypeIdentifiers

struct ContactSheetPanel: View {
  @Bindable var studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var loupe = false
  @State private var title = ""
  @State private var style = ContactSheet.Style.filmstrip
  @State private var negative = false
  @State private var rotate180 = false
  @State private var negativeEdges = true
  @State private var positiveEdges = false
  @State private var selected = false
  @State private var fullRoll = false
  @State private var showingRoll = false
  @State private var cached: (Selection, ContactSheet)?
  @State private var preview: (Request, CGImage)?
  @State private var failure: String?
  @State private var saving = false
  @State private var saved: URL?

  init(studio: Studio) {
    self.studio = studio
    if let first = studio.proofRoll.entries.first?.proof {
      _fullRoll = State(initialValue: true)
      _negative = State(initialValue: first.negative)
      _negativeEdges = State(initialValue: !first.negative || first.scannedEdges)
      _positiveEdges = State(initialValue: !first.negative && first.scannedEdges)
    }
  }
  private var assembled: Bool {
    style == .filmstrip && fullRoll && showingRoll && !studio.proofRoll.isEmpty
  }

  private struct Selection: Equatable {
    let source: UUID
    let rollRevision: UUID?
    let indices: [Int]
    let style: ContactSheet.Style
    let negative, scannedEdges, reverseStrip, fullRoll, rotate180: Bool
    let format: EdgeFormat?
    let edits: [Adjust]
    let crops: [CGRect]
    let partial: [Bool]
  }
  private struct Request: Equatable {
    let selection: Selection
    let title: String
    let label: FilmLabel
  }
  private var indices: [Int] {
    selected ? studio.selectedIndices : Array(studio.frames.indices)
  }
  private var edges: Binding<Bool> { negative ? $negativeEdges : $positiveEdges }
  private var canUseScannedEdges: Bool {
    guard style == .filmstrip, let strip = studio.strip else { return false }
    return ScannedFilm.available(
      strip: strip, frames: studio.frames, edits: studio.edits, indices: indices)
  }
  private var request: Request {
    if assembled, let first = studio.proofRoll.entries.first?.proof {
      let key = Selection(
        source: studio.id, rollRevision: studio.proofRoll.revision, indices: [], style: .filmstrip,
        negative: first.negative, scannedEdges: first.scannedEdges, reverseStrip: false,
        fullRoll: true, rotate180: false, format: nil, edits: [], crops: [], partial: [])
      return Request(
        selection: key, title: String(studio.proofTitle.prefix(128)), label: studio.proofRoll.label)
    }
    let scanned = edges.wrappedValue && canUseScannedEdges
    let key = Selection(
      source: studio.id, rollRevision: nil, indices: indices, style: style, negative: negative,
      scannedEdges: scanned, reverseStrip: canReverse && studio.filmLabel.reversed == true,
      fullRoll: style == .filmstrip && fullRoll, rotate180: !negative && rotate180,
      format: style == .filmstrip && !fullRoll && !scanned ? studio.filmLabel.format : nil,
      edits: studio.edits,
      crops: studio.frames.map(\.rect), partial: studio.frames.map(\.partial))
    return Request(selection: key, title: String(title.prefix(128)), label: studio.filmLabel)
  }
  private var ready: Bool { preview?.0 == request }
  private var canReverse: Bool { style == .filmstrip || (!negative && includes(negative: true)) }
  private func includes(negative: Bool) -> Bool {
    indices.contains { studio.edits.indices.contains($0) && studio.edits[$0].negative == negative }
  }

  var body: some View {
    let current = request
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Label(tr("Bảng ảnh", "Contact Sheet"), systemImage: "film.stack")
          .font(.headline).fixedSize()
        Spacer()
        Text(assembled ? studio.proofRoll.label.stock : studio.source?.lastPathComponent ?? "")
          .font(.system(.caption, design: .monospaced))
          .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
        Toggle(tr("Kính lúp 4×", "Loupe 4×"), systemImage: "magnifyingglass", isOn: $loupe)
          .toggleStyle(.button).keyboardShortcut("l").disabled(!ready)
        Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(.horizontal, 20).padding(.vertical, 15)
      Divider()
      HStack(spacing: 0) {
        proof.frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(red: 0.066, green: 0.068, blue: 0.073))
        Divider()
        VStack(spacing: 0) {
          ScrollView { controls.padding(.horizontal, 20).padding(.vertical, 18) }
            .scrollBounceBehavior(.basedOnSize)
          Divider()
          exportControls.padding(.horizontal, 20).padding(.vertical, 16)
        }.frame(width: 312)
      }
    }
    .frame(width: 920, height: 610)
    .background(Color(red: 0.138, green: 0.14, blue: 0.148))
    .foregroundStyle(Color(red: 0.963, green: 0.954, blue: 0.931))
    .preferredColorScheme(.dark)
    .tint(.gray)
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .task(id: current) { await refresh(current) }
  }
  private var proof: some View {
    ZStack {
      if let (previous, image) = preview, previous.selection == request.selection {
        picture(image).modifier(LoupeOverlay(image: image, enabled: loupe, zoom: 4)).shadow(
          color: .black.opacity(0.42), radius: 12, y: 5
        )
        .padding(22)
        .accessibilityLabel(tr("Bản xem trước bảng ảnh", "Contact sheet preview"))
      }
      if !ready, failure == nil, preview?.0.selection != request.selection {
        ProgressView(tr("Đang ghép ảnh", "Preparing sheet"))
      }
    }
  }
  private var controls: some View {
    VStack(alignment: .leading, spacing: 13) {
      field(tr("Kiểu trình bày", "Layout")) { name in
        Picker(name, selection: $style) {
          Text(tr("Dải phim", "Filmstrip")).tag(ContactSheet.Style.filmstrip)
          Text(tr("Cổ điển", "Classic")).tag(ContactSheet.Style.classic)
        }.labelsHidden()
      }
      if style == .filmstrip {
        field(tr("Cỡ bảng", "Sheet size")) { name in
          Picker(name, selection: $fullRoll) {
            Text(tr("Vừa ảnh", "Fit scans")).tag(false)
            Text(tr("Cả cuộn · 40", "Full roll · 40")).tag(true)
          }.labelsHidden()
        }
        if fullRoll && !studio.proofRoll.isEmpty {
          Picker(tr("Xem", "Preview"), selection: $showingRoll) {
            Text(tr("Dải này", "Current strip")).tag(false)
            Text(tr("Cuộn ghép", "Roll") + "  \(studio.proofRoll.count)/40").tag(true)
          }.labelsHidden()
        }
      }
      if assembled {
        ProofRollContents(roll: studio.proofRoll) { id in
          studio.proofRoll = studio.proofRoll.removing(id)
          if studio.proofRoll.isEmpty {
            showingRoll = false
            studio.proofTitle = ""
          }
        }
      } else {
        stripControls
        if style == .filmstrip { numbering }
      }
      Divider()
      field(tr("Tiêu đề", "Title")) { name in
        TextField(name, text: assembled ? $studio.proofTitle : $title)
      }
      if style == .filmstrip && !assembled {
        field(tr("Tên phim", "Film stock")) { name in
          TextField(
            name, text: $studio.filmLabel.stockText,
            prompt: Text(tr("Ví dụ, Kodak Pro 100", "e.g. Kodak Pro 100")))
        }
      }
    }
    .pickerStyle(.segmented).textFieldStyle(.roundedBorder)
  }

  @ViewBuilder private var stripControls: some View {
    field(tr("Khung ảnh", "Frames")) { name in
      Picker(name, selection: $selected) {
        Text(tr("Cả dải", "All") + " (\(studio.frames.count))").tag(false)
        Text(tr("Đã chọn", "Selected") + " (\(studio.selectedIndices.count))")
          .tag(true).disabled(studio.selectedIndices.isEmpty)
      }.labelsHidden()
    }
    field(tr("Bản in", "Print")) { name in
      Picker(name, selection: $negative) {
        Text(tr("Dương bản", "Positive")).tag(false)
        Text(tr("Âm bản", "Negative")).tag(true)
      }.labelsHidden()
      if canUseScannedEdges {
        Toggle(tr("Dùng viền phim gốc", "Scanned edges"), isOn: edges)
      }
      if !negative {
        Toggle(tr("Xoay ảnh 180°", "Rotate photos 180°"), isOn: $rotate180)
          .help(tr("Giữ nguyên thứ tự và số khung.", "Keeps frame order and numbers."))
      }
      if canReverse {
        let reversed = Binding(
          get: { studio.filmLabel.reversed == true },
          set: { studio.filmLabel.reversed = $0 ? true : nil })
        Toggle(tr("Đảo chiều dải phim", "Reverse strip"), isOn: reversed)
      }
      Text(description).font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  private func field<Content: View>(_ name: String, @ViewBuilder content: (String) -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 6) {
      Text(name).font(.headline)
      content(name)
    }
  }
}

extension ContactSheetPanel {
  @ViewBuilder private var numbering: some View {
    if fullRoll || !request.selection.scannedEdges {
      HStack(alignment: .top, spacing: 12) {
        field(tr("Số đầu dải", "First frame")) { name in
          let first = Binding(
            get: { studio.filmLabel.first },
            set: { studio.filmLabel.first = min(99, max(0, $0)) })
          HStack(spacing: 4) {
            TextField(name, value: first, format: .number.grouping(.never))
              .multilineTextAlignment(.center).monospacedDigit().frame(width: 46)
            if studio.filmLabel.firstA == true { Text("A").monospaced() }
            Stepper(name, value: first, in: 0...99).labelsHidden()
          }
        }.fixedSize()
        field(tr("Đánh số", "Numbering")) { name in
          Picker(name, selection: $studio.filmLabel.descending) {
            Text(tr("Tăng dần", "Ascending")).tag(false)
            Text(tr("Giảm dần", "Descending")).tag(true)
          }.labelsHidden().controlSize(.small).frame(maxWidth: .infinity)
        }
      }
      if !fullRoll,
        indices.contains(where: {
          studio.filmLabel.exportNumber(at: $0, count: studio.frames.count) < 0
        })
      {
        Label(
          tr("Số khung nhỏ hơn 0 sẽ không được in.", "Frame numbers below zero will be omitted."),
          systemImage: "exclamationmark.triangle"
        ).font(.caption).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
  private var exportTitle: String {
    if saving { return tr("Đang lưu…", "Saving…") }
    if assembled { return tr("Xuất JPEG cả cuộn…", "Export roll JPEG…") }
    if request.selection.fullRoll { return tr("Xuất JPEG dải này…", "Export strip JPEG…") }
    return tr("Xuất JPEG…", "Export JPEG…")
  }
  private var exportControls: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let failure {
        Text(failure).font(.callout).foregroundStyle(.red).lineLimit(3).textSelection(.enabled)
      } else if let saved {
        Button(tr("Hiện trong Finder", "Show in Finder"), systemImage: "folder") {
          NSWorkspace.shared.activateFileViewerSelecting([saved])
        }.buttonStyle(.link)
      }
      if let (previous, image) = preview, previous.selection == request.selection {
        Text("\(image.width) × \(image.height) px  ·  300 dpi  ·  sRGB")
          .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
      }
      if request.selection.fullRoll && !assembled {
        Button(action: addStrip) {
          Label(tr("Ghép vào cuộn", "Add strip to roll"), systemImage: "plus")
            .frame(maxWidth: .infinity)
        }.controlSize(.large).disabled(!ready)
      }
      Button(action: save) {
        Label(exportTitle, systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
          .foregroundStyle(.black)
      }.buttonStyle(.borderedProminent).controlSize(.large).tint(amber).disabled(!ready)
    }
  }
  private var description: String {
    if request.selection.scannedEdges {
      return tr(
        "Hiện cả khung và viền phim gốc, kể cả phần ngoài vùng cắt.",
        "Includes the entire exposure and scanned edges, even outside your crop.")
    }
    if !negative && includes(negative: true) {
      return tr(
        "Giữ vùng cắt và màu đã chỉnh. Ảnh từ âm bản theo chiều dải phim.",
        "Keeps crops and color edits. Negatives follow the strip’s orientation.")
    }
    if !negative {
      return tr(
        "Giữ vùng cắt, chiều ảnh và màu đã chỉnh của từng khung.",
        "Includes each frame’s crop, orientation and color edits.")
    }
    if includes(negative: false) {
      return tr(
        "Khung có dấu † là âm bản mô phỏng bằng cách đảo màu ảnh dương bản.",
        "Frames marked † are simulated negatives made by inverting a positive.")
    }
    if style == .filmstrip {
      return tr(
        "Giữ vùng cắt và chiều dải phim. Viền lấy màu từ nền phim.",
        "Keeps your crop and the strip’s orientation. Borders use the film base color.")
    }
    return tr(
      "Giữ màu âm bản gốc, vùng cắt và chiều ảnh của từng khung.",
      "Keeps the film mask, crop and orientation of each frame.")
  }
}

extension ContactSheetPanel {
  private func refresh(_ current: Request) async {
    failure = nil
    saved = nil
    let selection = current.selection
    do {
      let sheet: ContactSheet
      if selection.rollRevision != nil {
        sheet = try studio.proofRoll.sheet()
      } else if let (key, previous) = cached, key == selection {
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
            negative: selection.negative, style: selection.style,
            scannedEdges: selection.scannedEdges, reverseStrip: selection.reverseStrip,
            fullRoll: selection.fullRoll, rotate180: selection.rotate180, format: selection.format)
        }
        try Task.checkCancellation()
        cached = (selection, sheet)
      }
      let image = try await Emulsion.background {
        try sheet.render(title: current.title, label: current.label)
      }
      guard !Task.isCancelled, current == request else { return }
      preview = (current, image)
    } catch is CancellationError {
      return
    } catch {
      if !Task.isCancelled { failure = error.localizedDescription }
    }
  }
  private func addStrip() {
    guard ready, !assembled, let (key, sheet) = cached, key == request.selection else { return }
    do {
      let name = studio.source?.lastPathComponent ?? tr("Dải phim", "Filmstrip")
      let roll = try studio.proofRoll.adding(sheet, label: request.label, name: name)
      if studio.proofRoll.isEmpty { studio.proofTitle = request.title }
      studio.proofRoll = roll
      showingRoll = true
    } catch {
      failure = error.localizedDescription
    }
  }
  private func save() {
    guard ready, let (_, image) = preview else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.jpeg]
    panel.message = tr("Chọn tên tệp mới cho bảng ảnh.", "Choose a new filename for this sheet.")
    let name =
      assembled
      ? "Emulsion" : studio.source?.deletingPathExtension().lastPathComponent ?? "Emulsion"
    panel.nameFieldStringValue =
      name + (request.selection.fullRoll ? "-Roll-40" : "")
      + (request.selection.negative ? "-Contact-Negative.jpg" : "-Contact-Positive.jpg")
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
