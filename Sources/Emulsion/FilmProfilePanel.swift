import SwiftUI
import UniformTypeIdentifiers

enum FilmLook: CaseIterable {
  case current, neutral, warm, vivid, monochrome, imported

  var title: String {
    switch self {
    case .current: tr("Chỉnh sửa hiện tại", "Current Edit")
    case .neutral: tr("Trung tính", "Neutral")
    case .warm: tr("Nắng nhẹ", "Soft Sun")
    case .vivid: tr("Rực rỡ", "Vivid")
    case .monochrome: tr("Đen trắng", "Monochrome")
    case .imported: tr("Đã nhập", "Imported")
    }
  }

  func edit(current: Adjust, imported: FilmProfile?, negative: Bool) -> Adjust {
    var result =
      switch self {
      case .current: current
      case .neutral: Adjust()
      case .warm:
        Adjust(exposure: 0.12, contrast: 0.96, saturation: 0.94, cyan: -0.03, yellow: 0.04)
      case .vivid:
        Adjust(contrast: 1.1, saturation: 1.18, cyan: 0.015, yellow: -0.02, midtone: 1.04)
      case .monochrome:
        Adjust(contrast: 1.14, monochrome: true, midtone: 1.05)
      case .imported: imported?.applying(to: current) ?? current
      }
    if self != .imported { result.autoColor = current.autoColor }
    result.negative = negative
    return result
  }
}

struct FilmProfileDraft {
  let current: Adjust
  private(set) var look = FilmLook.current
  private(set) var imported: FilmProfile?
  var name = FilmLook.current.title
  var negative: Bool

  init(current: Adjust) {
    self.current = current
    negative = current.negative
  }

  var edit: Adjust {
    look.edit(current: current, imported: imported, negative: negative)
  }

  mutating func use(_ profile: FilmProfile) {
    imported = profile
    select(.imported)
  }

  mutating func select(_ option: FilmLook) {
    look = option
    name = option.title
    if option == .current { negative = current.negative }
    if option == .imported, let imported {
      name = imported.name
      negative = imported.applying(to: current).negative
    }
  }
}

struct FilmProfileComparison: View {
  let index: Int
  let before, after: CGImage

  var body: some View {
    HStack(spacing: 8) {
      comparisonFrame(before, label: tr("TRƯỚC", "BEFORE"), highlight: false)
      comparisonFrame(after, label: tr("SAU", "AFTER"), highlight: true)
    }
  }

  private func comparisonFrame(_ image: CGImage, label: String, highlight: Bool) -> some View {
    VStack(spacing: 8) {
      picture(image).frame(maxWidth: .infinity, maxHeight: .infinity)
      HStack {
        Text(label).font(.caption.bold()).tracking(1.5).foregroundStyle(
          highlight ? amber : .secondary)
        Spacer()
        Text(tr("Khung \(index+1)", "Frame \(index+1)")).monospacedDigit().foregroundStyle(
          .secondary)
      }
      .font(.caption)
    }
    .padding(10)
  }
}

private struct FilmProof: Equatable {
  let selection: FilmProfileTarget
  let edit: Adjust
}

struct FilmProfilePanel: View {
  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var draft: FilmProfileDraft
  @State private var selected = false
  @State private var completed: FilmProof?
  @State private var images: [CGImage] = []
  @State private var previewError: String?
  @State private var fileError: String?
  @State private var operation: Task<Void, Never>?

  init(studio: Studio) {
    self.studio = studio
    _draft = State(initialValue: FilmProfileDraft(current: studio.adjust))
  }

  private var proof: FilmProof {
    FilmProof(
      selection: FilmProfileTarget(studio, selected: selected),
      edit: draft.edit)
  }

  var body: some View {
    let request = proof
    let profile = try? FilmProfile(name: draft.name, adjust: request.edit)
    VStack(alignment: .leading, spacing: 16) {
      header(profile)
      compare(request)
      controls
      Divider()
      actions(profile, request)
    }
    .padding(24).frame(width: 808)
    .disabled(operation != nil || studio.job != nil)
    .overlay {
      if let operation {
        VStack {
          ProgressView()
          Button(tr("Hủy", "Cancel")) { operation.cancel() }
        }.padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
      }
    }
    .interactiveDismissDisabled(operation != nil)
    .task(id: request) { await render(request) }
    .onDisappear { operation?.cancel() }
    .alert(
      tr("Preset màu", "Film Presets"),
      isPresented: Binding(get: { fileError != nil }, set: { if !$0 { fileError = nil } })
    ) {
      Button(tr("Đóng", "Close"), role: .cancel) {}
    } message: {
      Text(fileError ?? "")
    }
  }

  private func header(_ profile: FilmProfile?) -> some View {
    HStack(spacing: 10) {
      Image(systemName: "camera.filters").font(.title).foregroundStyle(amber)
      Text(tr("Preset màu", "Film Presets")).font(.title2.weight(.semibold))
      Spacer()
      Button(tr("Nhập JSON…", "Import JSON…"), systemImage: "square.and.arrow.down") {
        openProfile()
      }
      Button(tr("Xuất JSON mới…", "Export New JSON…"), systemImage: "square.and.arrow.up") {
        if let profile { saveProfile(profile) }
      }.disabled(profile == nil)
    }
  }

  private func compare(_ request: FilmProof) -> some View {
    ZStack {
      if let i = request.selection.previewIndex {
        if completed == request, images.count == 2 {
          FilmProfileComparison(index: i, before: images[0], after: images[1])
        } else if let previewError {
          Label(previewError, systemImage: "exclamationmark.triangle").foregroundStyle(amber)
        } else {
          ProgressView(tr("Đang dựng bản thử", "Rendering preview"))
        }
      } else {
        Text(tr("Chưa chọn khung nào.", "No frames selected.")).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity).frame(height: 258)
    .background(Color(white: 0.055), in: RoundedRectangle(cornerRadius: 8))
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 14) {
      Picker(
        tr("Phong cách", "Look"), selection: Binding(get: { draft.look }, set: { draft.select($0) })
      ) {
        ForEach(FilmLook.allCases, id: \.self) { option in
          if option != .imported || draft.imported != nil { Text(option.title).tag(option) }
        }
      }.pickerStyle(.segmented).labelsHidden()
      HStack(spacing: 20) {
        VStack(alignment: .leading, spacing: 6) {
          Text(tr("Tên preset", "Preset name")).font(.callout.weight(.medium))
          TextField(tr("Tên preset", "Preset name"), text: $draft.name).textFieldStyle(
            .roundedBorder)
        }
        VStack(alignment: .leading, spacing: 6) {
          Text(tr("Phim đầu vào", "Film input")).font(.callout.weight(.medium))
          Picker(tr("Phim đầu vào", "Film input"), selection: $draft.negative) {
            Text(tr("Âm bản → Dương bản", "Negative → Positive")).tag(true)
            Text(tr("Dương bản", "Positive")).tag(false)
          }.labelsHidden().pickerStyle(.segmented)
        }.frame(width: 300)
      }
    }
  }

  private func actions(_ profile: FilmProfile?, _ request: FilmProof) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      if profile == nil {
        Text(tr("Nhập tên từ 1 đến 80 ký tự.", "Enter a name of 1 to 80 characters."))
          .foregroundStyle(amber)
      } else {
        Text(
          tr(
            "Giữ nguyên vùng cắt, chiều ảnh và mẫu nền phim của từng khung.",
            "Each frame keeps its crop, orientation and film base sample.")
        )
        .foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        let count = studio.selectedIndices.count
        Picker(tr("Áp dụng cho", "Apply to"), selection: $selected) {
          Text(tr("Khung này", "Current Frame")).tag(false)
          Text(tr("Đã chọn (\(count))", "Selected (\(count))")).tag(true).disabled(count == 0)
        }.pickerStyle(.segmented).fixedSize()
        Spacer()
        Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("Áp dụng", "Apply")) {
          guard let profile, request == completed else { return }
          perform {
            try await studio.applyProfile(profile, to: request.selection)
            dismiss()
          }
        }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
          .disabled(profile == nil || request != completed)
      }
    }
  }

  private func render(_ request: FilmProof) async {
    completed = nil
    previewError = nil
    guard request.selection.previewIndex != nil else { return }
    do {
      let preview = try FilmProfile(name: draft.look.title, adjust: request.edit)
      let pair = try await studio.previewProfile(preview, for: request.selection)
      guard !Task.isCancelled, proof == request else { return }
      images = pair
      completed = request
    } catch is CancellationError {
      return
    } catch {
      guard !Task.isCancelled, proof == request else { return }
      previewError = error.localizedDescription
    }
  }

  private func perform(_ work: @escaping @MainActor () async throws -> Void) {
    guard operation == nil else { return }
    operation = Task {
      defer { operation = nil }
      do {
        try await work()
      } catch is CancellationError {
        return
      } catch {
        fileError = error.localizedDescription
      }
    }
  }

  private func openProfile() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    panel.prompt = tr("Nhập preset", "Import Preset")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    perform {
      let profile = try await FilmProfile.load(url)
      try Task.checkCancellation()
      draft.use(profile)
    }
  }

  private func saveProfile(_ profile: FilmProfile) {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.message = tr(
      "Chọn tên mới để giữ nguyên công thức và preset đã lưu.",
      "Choose a new filename to keep existing recipes and presets intact.")
    let stem = profile.name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(
      separator: "-")
    panel.nameFieldStringValue =
      stem.utf8.count <= 220 ? "Emulsion - \(stem).json" : "Emulsion.json"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    perform { try await profile.write(to: url) }
  }
}
