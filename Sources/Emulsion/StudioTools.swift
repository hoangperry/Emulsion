import SwiftUI

enum StudioPanel: String, Identifiable {
  case profile, contact
  var id: String { rawValue }
}

extension Studio {
  private var canOpenImage: Bool { panel == nil && !scanning && job == nil && error == nil }
  var shouldConfirmOpen: Bool { canOpenImage && pendingImage != nil }

  func openWhenReady(_ url: URL) {
    guard pendingImage == nil else { return }
    if canOpenImage && source == nil && strip == nil {
      load(url)
    } else {
      pendingImage = url
    }
  }
}

struct ConfirmDeferredOpen: ViewModifier {
  @Bindable var studio: Studio

  func body(content: Content) -> some View {
    content.alert(
      tr("Mở ảnh mới?", "Open another image?"),
      isPresented: Binding(
        get: { studio.shouldConfirmOpen },
        set: { if !$0 { studio.pendingImage = nil } }
      ), presenting: studio.pendingImage
    ) { url in
      Button(tr("Giữ ảnh hiện tại", "Keep Current Image"), role: .cancel) {}
      Button(tr("Mở ảnh mới", "Open Image")) { studio.load(url) }
    } message: { url in
      let file = url.lastPathComponent
      Text(
        tr(
          "Mở \(file) sẽ bỏ các chỉnh sửa chưa lưu. Nếu chọn nhiều ảnh, chỉ ảnh đầu sẽ mở.",
          "Opening \(file) discards unsaved edits. If multiple files are waiting, only the first opens."
        ))
    }
  }
}

struct LanguageMenu: View {
  @AppStorage(AppLanguage.key) private var language = AppLanguage.system

  var body: some View {
    Menu {
      Picker(tr("Ngôn ngữ", "Language"), selection: $language) {
        ForEach(AppLanguage.allCases, id: \.self) { choice in
          Text(choice.label).tag(choice)
        }
      }.pickerStyle(.inline)
    } label: {
      Label(tr("Ngôn ngữ", "Language"), systemImage: "globe")
        .labelStyle(.iconOnly)
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .help(tr("Ngôn ngữ", "Language"))
  }
}

struct ProfileMenu: View {
  @Bindable var studio: Studio

  var body: some View {
    Menu(tr("Hồ sơ phim", "Profiles")) {
      Button(tr("Bảng ảnh…", "Contact Sheet…"), systemImage: "rectangle.grid.3x2") {
        studio.panel = .contact
      }
      Button(tr("Preset màu…", "Film Presets…"), systemImage: "slider.horizontal.3") {
        studio.panel = .profile
      }
    }
    .fixedSize()
    .disabled(studio.strip == nil || studio.frames.isEmpty)
    .sheet(item: $studio.panel) { panel in
      switch panel {
      case .contact: ContactSheetPanel(studio: studio)
      case .profile: FilmProfilePanel(studio: studio)
      }
    }
  }
}
