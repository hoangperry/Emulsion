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
  @State private var loading = true
  @State private var archiveFailure: String?
  @State private var damaged = false
  @State private var rollOnly: Bool

  init(studio: Studio) {
    self.studio = studio
    let solo = studio.strip == nil || (studio.resumeProof && studio.installedFormat != .standard)
    _rollOnly = State(initialValue: solo)
    _style = State(
      initialValue: solo || studio.installedFormat == .standard ? .filmstrip : .classic)
  }
  private var assembled: Bool {
    style == .filmstrip && fullRoll && showingRoll && !studio.proofRoll.isEmpty
      && archiveFailure == nil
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
    let current = loading || (rollOnly && !assembled) ? nil : request
    VStack(spacing: 0) {
      HStack(spacing: 16) {
        Label(tr("Bảng ảnh", "Contact Sheet"), systemImage: "film.stack")
          .font(.headline).fixedSize()
        Spacer()
        Text(
          assembled || rollOnly
            ? studio.proofRoll.label.stock : studio.source?.lastPathComponent ?? ""
        )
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
          ScrollView { if !loading { controls.padding(.horizontal, 20).padding(.vertical, 18) } }
            .scrollBounceBehavior(.basedOnSize)
          Divider()
          if !loading && (!rollOnly || assembled) {
            exportControls.padding(.horizontal, 20).padding(.vertical, 16)
          }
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
    .task { await restoreRoll() }
    .task(id: current) {
      if let current { await refresh(current) }
    }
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
      if !loading && rollOnly && !assembled {
        ContentUnavailableView(tr("Không có cuộn ghép", "No proof roll"), systemImage: "film.stack")
      } else if !ready, failure == nil, preview?.0.selection != request.selection {
        ProgressView(tr("Đang ghép ảnh", "Preparing sheet"))
      }
    }
  }
  private var controls: some View {
    VStack(alignment: .leading, spacing: 13) {
      if let archiveFailure {
        Text(archiveFailure).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
        if damaged { DeleteProofButton { updateRoll(ProofRoll(), "") } }
        if let failure, rollOnly { Text(failure).foregroundStyle(.red) }
      }
      if !rollOnly {
        if studio.installedFormat == .standard {
          ProofLayoutControls(
            style: $style, fullRoll: $fullRoll, showingRoll: $showingRoll,
            count: archiveFailure == nil ? studio.proofRoll.count : 0)
        } else {
          Text(studio.installedFormat.title + tr(" · Cổ điển", " · Classic")).font(.headline)
        }
      }
      if assembled {
        ProofRollContents(roll: studio.proofRoll, title: studio.proofTitle, update: updateRoll)
      } else if !rollOnly {
        stripControls
        if style == .filmstrip {
          ProofNumbering(
            studio: studio, fullRoll: fullRoll, scannedEdges: request.selection.scannedEdges,
            indices: indices)
        }
        Divider()
        Self.proofField(tr("Tiêu đề", "Title")) { name in
          TextField(name, text: $title)
        }
        if style == .filmstrip {
          Self.proofField(tr("Tên phim", "Film stock")) { name in
            TextField(
              name, text: $studio.filmLabel.stockText,
              prompt: Text(tr("Ví dụ, Kodak Pro 100", "e.g. Kodak Pro 100")))
          }
        }
      }
    }
    .pickerStyle(.segmented).textFieldStyle(.roundedBorder)
  }

  @ViewBuilder private var stripControls: some View {
    Self.proofField(tr("Khung ảnh", "Frames")) { name in
      Picker(name, selection: $selected) {
        Text(tr("Cả dải", "All") + " (\(studio.frames.count))").tag(false)
        Text(tr("Đã chọn", "Selected") + " (\(studio.selectedIndices.count))")
          .tag(true).disabled(studio.selectedIndices.isEmpty)
      }.labelsHidden()
    }
    Self.proofField(tr("Bản in", "Print")) { name in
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
      Text(
        ProofCaption.description(
          scannedEdges: request.selection.scannedEdges, negative: negative,
          hasPositive: includes(negative: false), hasNegative: includes(negative: true),
          style: style)
      ).font(.callout).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

}

extension ContactSheetPanel {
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
      if request.selection.fullRoll && !assembled && archiveFailure == nil {
        Text(tr("Bản xem trước sẽ được lưu trên máy.", "Previews will be saved on this Mac."))
          .font(.caption).foregroundStyle(.secondary)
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

}

extension ContactSheetPanel {
  private func restoreRoll() async {
    let resume = studio.resumeProof || rollOnly
    studio.resumeProof = false
    defer { loading = false }
    guard rollOnly || studio.installedFormat == .standard else { return }
    do {
      try await studio.restoreProofRoll()
      guard let first = studio.proofRoll.entries.first?.proof else { return }
      showingRoll = resume
      fullRoll = true
      negative = first.negative
      negativeEdges = !first.negative || first.scannedEdges
      positiveEdges = !first.negative && first.scannedEdges
    } catch is CancellationError {
      return
    } catch {
      archiveFailure = error.localizedDescription
      damaged = error as? ProofArchive.Problem == .damaged
    }
  }

  private func updateRoll(_ roll: ProofRoll, _ title: String) {
    guard !saving else { return }
    saving = true
    failure = nil
    Task {
      defer { saving = false }
      do {
        try await studio.saveProofRoll(roll, title: title, damaged: damaged)
        damaged = false
        archiveFailure = nil
        showingRoll = !roll.isEmpty
        if rollOnly && roll.isEmpty { dismiss() }
      } catch {
        failure = error.localizedDescription
      }
    }
  }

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
      let roll = try studio.proofRoll.adding(
        sheet, label: request.label, name: name, title: request.title)
      updateRoll(roll, studio.proofRoll.isEmpty ? request.title : studio.proofTitle)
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
