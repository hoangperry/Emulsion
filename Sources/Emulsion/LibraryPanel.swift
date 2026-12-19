import SwiftUI

@MainActor @Observable final class LibraryBrowser {
  private let store: LibraryStore
  private(set) var rolls: [LibraryRoll] = []
  private(set) var ready = false
  var selection: UUID?
  var query = ""

  init(store: LibraryStore) {
    self.store = store
  }

  var visible: [LibraryRoll] { rolls.filter { $0.matches(query) } }
  var selected: LibraryRoll? { visible.first { $0.id == selection } ?? visible.first }

  func load(source: URL?) async throws {
    let store = self.store
    let loaded = try await background { try store.read() }
    try Task.checkCancellation()
    rolls = loaded
    let containing = loaded.first { roll in
      roll.strips.contains { $0.source == source?.standardizedFileURL }
    }
    selection = containing?.id ?? loaded.first?.id
    ready = true
  }

  func save(_ roll: LibraryRoll) async throws {
    var updated = rolls
    if let index = updated.firstIndex(where: { $0.id == roll.id }) {
      updated[index] = roll
    } else {
      updated.insert(roll, at: 0)
    }
    try await commit(updated)
    if !roll.matches(query) { query = "" }
    selection = roll.id
  }

  func remove(_ roll: LibraryRoll) async throws {
    try await commit(rolls.filter { $0.id != roll.id })
    selection = visible.first?.id
  }

  private func commit(_ updated: [LibraryRoll]) async throws {
    guard ready else { throw CocoaError(.fileReadUnknown) }
    let previous = rolls
    let store = self.store
    try await background { try store.write(updated, replacing: previous) }
    rolls = updated
  }
}

struct LibraryPanel: View {
  private struct Confirmation {
    let title: String
    let message: String
    let button: String
    let action: () -> Void
  }

  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var browser: LibraryBrowser
  @State private var draft: LibraryRoll?
  @State private var confirmation: Confirmation?
  @State private var problem: String?
  @State private var operation: Task<Void, Never>?
  @State private var opening = false

  init(studio: Studio, browser: LibraryBrowser = LibraryBrowser(store: LibraryStore())) {
    self.studio = studio
    _browser = State(initialValue: browser)
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      HStack(spacing: 0) {
        sidebar
        Divider()
        if let roll = browser.selected {
          details(roll)
        } else {
          emptyState
        }
      }
      Divider()
      footer
    }
    .frame(width: 854, height: 520)
    .disabled(operation != nil || studio.job != nil)
    .overlay { if operation != nil { progress } }
    .interactiveDismissDisabled(operation != nil)
    .onDisappear { operation?.cancel() }
    .task {
      guard !browser.ready else { return }
      do {
        try await browser.load(source: studio.source)
      } catch is CancellationError {} catch { problem = error.localizedDescription }
    }
    .sheet(item: $draft) { roll in
      LibraryEditor(
        roll: roll, creating: !browser.rolls.contains { $0.id == roll.id },
        studio: studio, save: browser.save)
    }
    .alert(
      confirmation?.title ?? "",
      isPresented: Binding(
        get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }
      ), presenting: confirmation
    ) { item in
      Button(tr("Hủy", "Cancel"), role: .cancel) {}
      Button(item.button, role: .destructive, action: item.action)
    } message: { item in
      Text(item.message)
    }
    .alert(
      tr("Thư viện phim", "Film Library"),
      isPresented: Binding(
        get: { problem != nil }, set: { if !$0 { problem = nil } }
      )
    ) {
      Button(tr("Đóng", "Close"), role: .cancel) {}
    } message: {
      Text(problem ?? "")
    }
  }

  private var header: some View {
    HStack(spacing: 12) {
      Image(systemName: "film.stack").font(.title).foregroundStyle(amber)
      Text(tr("Thư viện phim", "Film Library")).font(.title2.weight(.semibold))
      Spacer()
      Button(tr("Cuộn mới…", "New Roll…"), systemImage: "plus") {
        draft = LibraryRoll(name: "", stock: studio.filmLabel.stock)
      }.disabled(!browser.ready)
    }.padding(18)
  }

  private var sidebar: some View {
    @Bindable var browser = browser
    return VStack(spacing: 6) {
      TextField(
        tr("Tìm cuộn, phim, máy ảnh…", "Search rolls, film, cameras…"), text: $browser.query
      )
      .textFieldStyle(.roundedBorder)
      .padding([.top, .horizontal], 12)
      .onChange(of: browser.query) { browser.selection = browser.selected?.id }
      List(browser.visible, selection: $browser.selection) { roll in
        VStack(alignment: .leading, spacing: 4) {
          Text(roll.name).font(.headline).lineLimit(1)
          Text([roll.date, roll.stock].filter { !$0.isEmpty }.joined(separator: " · "))
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }.padding(.vertical, 4)
      }.listStyle(.sidebar)
    }.frame(width: 238)
  }

  @ViewBuilder private var emptyState: some View {
    if !browser.ready {
      ContentUnavailableView(
        tr("Chưa tải được thư viện", "Library unavailable"), systemImage: "books.vertical")
    } else if browser.rolls.isEmpty {
      ContentUnavailableView {
        Label(tr("Chưa có cuộn phim", "No rolls yet"), systemImage: "film")
      } description: {
        Text(
          tr(
            "Chọn Cuộn mới để lưu thông tin phim và các dải đã chỉnh.",
            "Choose New Roll to keep film details and edited strips together."))
      }
    } else {
      ContentUnavailableView.search(text: browser.query)
    }
  }

  private func details(_ roll: LibraryRoll) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(roll.name).font(.title2.weight(.medium)).lineLimit(1).help(roll.name)
        Spacer()
        Button(tr("Sửa thông tin…", "Edit Roll…")) { draft = roll }
        Button(tr("Gỡ cuộn…", "Remove Roll…")) { remove(roll) }
      }
      Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
        GridRow {
          metadata(tr("Loại phim", "Film stock"), roll.stock)
          metadata("ISO", roll.iso)
          metadata(tr("Ngày chụp", "Date shot"), roll.date)
        }
        GridRow {
          metadata(tr("Máy ảnh", "Camera"), roll.camera)
          metadata(tr("Ống kính", "Lens"), roll.lens)
          metadata(tr("Lab tráng phim", "Processing lab"), roll.lab)
        }
      }.padding(.vertical, 4)
      Divider()
      stripHeader(roll)
      if roll.strips.isEmpty {
        Text(
          tr(
            "Mở ảnh rồi chọn Thêm dải hiện tại để lưu công thức vào cuộn.",
            "Open an image, then choose Add Current Strip to save its edits to this roll.")
        )
        .foregroundStyle(.secondary)
        Spacer()
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(roll.strips) { strip in
              stripRow(strip, roll)
              Divider()
            }
          }
        }
      }
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
  }

  private func metadata(_ key: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(key).font(.caption).foregroundStyle(.secondary)
      Text(value.isEmpty ? "—" : value).lineLimit(1).help(value)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func stripHeader(_ roll: LibraryRoll) -> some View {
    let count = roll.strips.count
    let exists = roll.strips.contains { $0.source == studio.source?.standardizedFileURL }
    return HStack {
      Text(tr("Dải phim", "Strips") + " · \(count)").font(.headline)
      Spacer()
      if exists {
        Button(tr("Cập nhật chỉnh sửa…", "Update Edits…")) { update(roll) }
      } else {
        Button(tr("Thêm dải hiện tại", "Add Current Strip"), systemImage: "plus") {
          saveCurrent(roll)
        }.disabled(studio.strip == nil || studio.source == nil)
      }
    }
  }

  private func stripRow(_ strip: LibraryStrip, _ roll: LibraryRoll) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "film").font(.title2)
        .foregroundStyle(strip.source == studio.source?.standardizedFileURL ? amber : .secondary)
      VStack(alignment: .leading, spacing: 4) {
        Text(strip.source.lastPathComponent).lineLimit(1).truncationMode(.middle)
        Text(strip.source.deletingLastPathComponent().path)
          .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
      }.help(strip.source.path)
      Spacer()
      Text(tr("\(strip.count) khung", strip.count == 1 ? "1 frame" : "\(strip.count) frames"))
        .foregroundStyle(.secondary).fixedSize()
      Button(tr("Mở", "Open")) { open(strip) }
      Button(tr("Gỡ dải khỏi cuộn", "Remove Strip from Roll"), systemImage: "minus.circle") {
        remove(roll, strip: strip)
      }.labelStyle(.iconOnly).buttonStyle(.plain)
        .help(tr("Gỡ dải khỏi cuộn", "Remove Strip from Roll"))
    }.padding(.vertical, 9)
  }

  private var footer: some View {
    HStack {
      VStack(alignment: .leading, spacing: 3) {
        if let source = studio.source {
          Text(tr("Đang mở", "Current") + " · " + source.lastPathComponent)
            .lineLimit(1).truncationMode(.middle)
        }
        Text(
          tr(
            "Thư viện chỉ lưu thông tin, đường dẫn và công thức trên máy. Hãy giữ ảnh gốc.",
            "The library stores details, paths and edits on this Mac. Keep your originals.")
        )
        .font(.callout).foregroundStyle(.secondary)
      }
      Spacer()
      Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
    }.padding(16)
  }

  private var progress: some View {
    VStack {
      ProgressView()
      if opening { Button(tr("Hủy", "Cancel")) { operation?.cancel() } }
    }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
  }
}

extension LibraryPanel {
  private func perform(_ action: @escaping @MainActor () async throws -> Void) {
    guard operation == nil else { return }
    operation = Task {
      defer {
        operation = nil
        opening = false
      }
      do { try await action() } catch is CancellationError {} catch {
        problem = error.localizedDescription
      }
    }
  }

  private func open(_ strip: LibraryStrip) {
    let resume = {
      opening = true
      perform {
        try await strip.reopen(in: studio)
        dismiss()
      }
    }
    if studio.strip == nil && studio.source == nil {
      resume()
      return
    }
    confirmation = Confirmation(
      title: tr("Mở dải đã lưu?", "Open Saved Strip?"),
      message: strip.source.lastPathComponent + "\n"
        + tr(
          "Chỉnh sửa chưa lưu của ảnh đang mở sẽ bị mất.",
          "You’ll lose any unsaved edits to the current image."),
      button: tr("Mở", "Open"), action: resume)
  }

  private func saveCurrent(_ roll: LibraryRoll) {
    perform {
      var updated = roll
      updated.save(try await LibraryStrip(studio))
      try await browser.save(updated)
    }
  }

  private func update(_ roll: LibraryRoll) {
    confirmation = Confirmation(
      title: tr("Thay công thức đã lưu?", "Replace Saved Edits?"),
      message: tr(
        "Lưu khung, màu và lựa chọn hiện tại vào cuộn \(roll.name). Ảnh gốc không thay đổi.",
        "Replace the saved crops, adjustments and selection in \(roll.name). The original stays intact."
      ),
      button: tr("Cập nhật", "Update")
    ) { saveCurrent(roll) }
  }

  private func remove(_ roll: LibraryRoll, strip: LibraryStrip? = nil) {
    let name = strip?.source.lastPathComponent ?? roll.name
    confirmation = Confirmation(
      title: tr("Gỡ khỏi thư viện?", "Remove from Library?"),
      message: name + "\n"
        + tr(
          "Các công thức liên quan sẽ bị gỡ. Ảnh gốc vẫn được giữ nguyên.",
          "This removes the associated edits. The original files stay intact."),
      button: tr("Gỡ", "Remove")
    ) {
      perform {
        if let strip {
          var updated = roll
          updated.strips.removeAll { $0.id == strip.id }
          try await browser.save(updated)
        } else {
          try await browser.remove(roll)
        }
      }
    }
  }
}
