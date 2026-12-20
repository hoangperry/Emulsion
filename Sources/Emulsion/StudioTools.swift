import SwiftUI

enum StudioPanel: String, Identifiable {
  case profile, contact, library, passes, quality, loupe, edges
  var id: String { rawValue }
}

extension Studio {
  private var canOpenImage: Bool { panel == nil && !scanning && job == nil && error == nil }
  var shouldConfirmOpen: Bool { canOpenImage && pendingImage != nil }

  func openWhenReady(
    _ url: URL, cameraNegative: Bool = false, allowEdgeReading: Bool = true,
    fullBorder: Bool = false, format: FilmFormat? = nil
  ) {
    guard pendingImage == nil else { return }
    if canOpenImage && source == nil && strip == nil {
      load(
        url, cameraNegative: cameraNegative, allowEdgeReading: allowEdgeReading,
        fullBorder: fullBorder, format: format)
    } else {
      pendingCamera = cameraNegative
      pendingEdges = allowEdgeReading
      pendingFullBorder = fullBorder
      pendingFormat = format ?? filmFormat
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
      Button(tr("Mở ảnh mới", "Open Image")) {
        studio.load(
          url, cameraNegative: studio.pendingCamera, allowEdgeReading: studio.pendingEdges,
          fullBorder: studio.pendingFullBorder, format: studio.pendingFormat)
      }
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

  }
}

struct ToolMenu: View {
  @Bindable var studio: Studio
  var body: some View {
    Menu(tr("Công cụ", "Tools")) {
      Button(tr("Ảnh âm bản từ máy ảnh…", "Camera Negative…"), systemImage: "camera") {
        studio.openCamera()
      }
      Button(tr("Mở lại cuộn ghép…", "Resume Proof Roll…"), systemImage: "film.stack") {
        studio.resumeProof = true
        studio.panel = .contact
      }.disabled(studio.proofRoll.isEmpty && !studio.proofArchive.exists)
      Button(tr("Thư viện phim…", "Film Library…"), systemImage: "books.vertical") {
        studio.panel = .library
      }
      Button(
        tr("Ghép hai lượt / Khử bụi IR…", "Merge Scans / IR Cleaning…"), systemImage: "square.stack"
      ) {
        studio.panel = .passes
      }
      Divider()
      Group {
        Button(tr("Kính lúp…", "Film Loupe…"), systemImage: "magnifyingglass") {
          studio.panel = .loupe
        }.keyboardShortcut("l")
        Button(tr("Kiểm tra khung và bụi…", "Frame Quality & Dust…"), systemImage: "scope") {
          studio.panel = .quality
        }
        Button(
          studio.readingEdges
            ? tr("Đang đọc viền…", "Reading Edges…") : tr("Thông tin viền phim…", "Film Edges…"),
          systemImage: "barcode.viewfinder"
        ) {
          studio.panel = .edges
        }.disabled(!studio.allowEdgeReading || !studio.initialAdjust.negative)
      }.disabled(studio.frames.isEmpty)
    }.fixedSize()
      .sheet(item: $studio.panel) { panel in
        switch panel {
        case .library: LibraryPanel(studio: studio)
        case .passes: PassPanel(studio: studio)
        case .quality: QualityPanel(studio: studio)
        case .loupe: FilmLoupePanel(studio: studio)
        case .edges: EdgePanel(studio: studio)
        case .contact: ContactSheetPanel(studio: studio)
        case .profile: FilmProfilePanel(studio: studio)
        }
      }
  }
}
