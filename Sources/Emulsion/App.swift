import SwiftUI

@main struct EmulsionApp: App {
  @State private var studio = Studio()
  @AppStorage(AppLanguage.key) private var language = AppLanguage.system

  init() {
    guard Scanner.isNativeProcess else { exit(EXIT_FAILURE) }
  }
  var body: some Scene {
    Window("Emulsion", id: "studio") {
      Workspace(studio: studio)
        .id(language)
        .environment(\.locale, Locale(identifier: language.resolved().rawValue))
        .preferredColorScheme(.dark).tint(amber)
        .frame(minWidth: 950, minHeight: 620)
        .onOpenURL { studio.openWhenReady($0) }
        .modifier(ConfirmDeferredOpen(studio: studio))
        .onAppear {
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
          let arguments = CommandLine.arguments
          if arguments.count >= 2, arguments[1].hasPrefix("/"), studio.source == nil {
            let hasRecipe =
              arguments.count == 4 && arguments[2] == "--recipe" && arguments[3].hasPrefix("/")
            studio.load(
              URL(fileURLWithPath: arguments[1]),
              recipe: hasRecipe ? URL(fileURLWithPath: arguments[3]) : nil)
          }
        }
    }.defaultSize(width: 1190, height: 790)
  }
}
let amber = Color(red: 1, green: 0.69, blue: 0.32)
func picture(_ image: CGImage) -> some View {
  Image(decorative: image, scale: 1).resizable().scaledToFit()
}
struct Workspace: View {
  @Bindable var studio: Studio
  @State private var columns = 0
  @State private var showInspector = true
  private var density: Int { columns > 0 ? columns : (studio.frames.count > 6 ? 6 : 3) }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      if studio.strip != nil {
        WorkspaceBar(
          studio: studio, columns: Binding(get: { density }, set: { columns = $0 }),
          showInspector: $showInspector)
        Divider()
        if studio.mode == Studio.lightTable {
          LightTable(studio: studio, columns: density).id(studio.id)
        } else {
          HStack(spacing: 0) {
            VStack(spacing: 0) {
              viewer.frame(maxWidth: .infinity, maxHeight: .infinity).padding(12)
              Divider()
              FrameDock(studio: studio)
            }.background(Color(white: 0.075))
            if showInspector {
              Divider()
              Inspector(studio: studio).frame(width: 300).background(Color(white: 0.115))
            }
          }
        }
        BatchBar(studio: studio)
      } else {
        Welcome(studio: studio)
      }
    }.background(Color(white: 0.105)).disabled(studio.job != nil).overlay {
      if !studio.scanning { Busy(studio: studio) }
    }
    .task(id: studio.snapshot) { await studio.refresh() }
    .sheet(isPresented: $studio.scanning) { ScanSheet(studio: studio) }
    .alert(
      "Emulsion",
      isPresented: Binding(
        get: { studio.error != nil && !studio.scanning }, set: { if !$0 { studio.error = nil } })
    ) {
      Button(tr("Đóng", "Close"), role: .cancel) {}
    } message: {
      Text(studio.error ?? "")
    }
  }

  @ViewBuilder var viewer: some View {
    if studio.mode == 3 {
      FrameMap(studio: studio)
    } else if studio.mode == 4 {
      if let reference = studio.reference, studio.referenceIndex == studio.index,
        let current = studio.proofs.first
      {
        VStack {
          HStack {
            VStack {
              picture(current)
              Text("Emulsion")
            }
            VStack {
              picture(reference)
              Text(tr("Bản lab", "Lab Scan"))
            }
          }
          HStack {
            Button(tr("So mẫu khác…", "Match Another Scan…")) { studio.matchReference() }
            if let original = studio.prior {
              Button(tr("Hoàn tác khớp màu", "Undo Match")) {
                studio.adjust = original
                studio.prior = nil
                studio.mode = 0
              }
            }
          }
        }
      } else {
        VStack(spacing: 12) {
          Image(systemName: "photo.on.rectangle.angled").font(.largeTitle).foregroundStyle(amber)
          Text(tr("So khớp với bản lab của cùng khung phim", "Match a lab scan of this frame"))
            .font(.title2)
          Text(
            tr(
              "Emulsion sẽ tự xác định chiều ảnh và thay các thiết lập màu của khung này.",
              "Emulsion estimates the orientation and replaces this frame’s color settings.")
          ).foregroundStyle(
            .secondary)
          Button(tr("Chọn ảnh lab…", "Choose Lab Scan…")) { studio.matchReference() }.buttonStyle(
            .borderedProminent)
        }
      }
    } else if studio.mode == 0, let image = studio.proofs.first {
      ProofView(studio: studio, image: image)
    } else if studio.proofs.count == 7 {
      let variants = Proof.variants(studio.adjust, tone: studio.mode == 2, step: studio.step)
      Grid(horizontalSpacing: 8, verticalSpacing: 8) {
        ForEach(0..<3, id: \.self) { row in
          GridRow {
            ForEach(0..<3, id: \.self) { col in
              let i = [[-1, 5, 2], [1, 0, 4], [3, 6, -1]][row][col]
              if i >= 0 {
                Button {
                  studio.adjust = variants[i].1
                } label: {
                  picture(studio.proofs[i]).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                      Text(variants[i].0).padding(4).background(.black.opacity(0.75))
                    }
                    .overlay(Rectangle().stroke(i == 0 ? amber : Color.clear, lineWidth: 2))
                }.buttonStyle(.plain)
              } else {
                Color.clear
              }
            }
          }
        }
      }
    } else {
      ProgressView()
    }
  }

  private var header: some View {
    HStack(spacing: 15) {
      if studio.strip != nil {
        Brand()
        Divider().frame(height: 17)
      }
      Text(studio.source?.lastPathComponent ?? "GT-X900  /  V700")
        .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).font(.callout)
      Spacer(minLength: 0)
      LanguageMenu()
      Divider().frame(height: 17)
      Button(tr("Quét phim", "Scan Film"), systemImage: "scanner") { studio.scanning = true }
        .buttonStyle(.plain).fixedSize()
      Button(tr("Mở ảnh", "Open Image"), systemImage: "folder") { studio.open() }
        .keyboardShortcut("o").buttonStyle(.plain).fixedSize()
      Divider().frame(height: 17)
      recipes.menuStyle(.borderlessButton)
      ToolMenu(studio: studio).menuStyle(.borderlessButton)
      ProfileMenu(studio: studio).menuStyle(.borderlessButton)
      exports
    }.padding(.horizontal, 20).frame(height: 54)
  }
  private var recipes: some View {
    Menu(tr("Công thức", "Recipe")) {
      Button(tr("Lưu khung và chỉnh màu…", "Save Frames and Adjustments…")) {
        studio.saveRecipe()
      }.keyboardShortcut("s")
      Button(tr("Nạp từ JSON…", "Load from JSON…")) { studio.openRecipe() }
      Divider()
      Button(tr("Khớp bản lab cùng khung…", "Match Lab Scan…")) { studio.matchReference() }
    }.fixedSize().disabled(studio.strip == nil)
  }
  private var exports: some View {
    Menu(tr("Xuất ảnh", "Export")) {
      let count = studio.selectedIndices.count
      Button(tr("Đã chọn (\(count)) · TIFF + JPEG", "Selected (\(count)) · TIFF + JPEG")) {
        studio.save(all: false, format: .both, selected: true)
      }.disabled(count == 0)
      Button(tr("Đã chọn (\(count)) · TIFF 16-bit", "Selected (\(count)) · 16-bit TIFF")) {
        studio.save(all: false, format: .tiff, selected: true)
      }.disabled(count == 0)
      Button(tr("Đã chọn (\(count)) · JPEG", "Selected (\(count)) · JPEG")) {
        studio.save(all: false, format: .jpeg, selected: true)
      }.disabled(count == 0)
      Divider()
      Button(tr("Khung này · TIFF 16-bit", "Current Frame · 16-bit TIFF")) {
        studio.save(all: false, format: .tiff)
      }
      Button(tr("Cả dải · TIFF 16-bit", "Entire Strip · 16-bit TIFF")) {
        studio.save(all: true, format: .tiff)
      }
      Button(tr("Khung này · JPEG", "Current Frame · JPEG")) {
        studio.save(all: false, format: .jpeg)
      }
      Button(tr("Cả dải · JPEG", "Entire Strip · JPEG")) {
        studio.save(all: true, format: .jpeg)
      }
      Divider()
      let total = studio.frames.count
      let first = studio.filmLabel.exportName(at: 0, count: total)
      let last = studio.filmLabel.exportName(at: max(0, total - 1), count: total)
      let range = "\(first) → \(last)"
      Toggle(
        tr("Đặt tên theo số phim", "Use film numbers") + "  ·  " + range,
        isOn: $studio.useFilmNumbers)
      Button(tr("Chỉnh số trong Bảng ảnh…", "Set numbers in Contact Sheet…")) {
        studio.panel = .contact
      }
    }.fixedSize().disabled(studio.strip == nil)
  }
}
struct Busy: View {
  let studio: Studio
  var body: some View {
    if studio.job != nil {
      VStack {
        ProgressView()
        Text(studio.status)
        Button(tr("Hủy", "Cancel")) { studio.job?.cancel() }
      }
      .padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
  }
}
extension Strip {
  var scanWarning: String? {
    switch (clippedBase, clippedShadows) {
    case (true, true):
      tr(
        "Mất chi tiết ở cả hai đầu dải sáng. Kiểm tra khe hiệu chuẩn và vị trí kính ANR hoặc khay phim.",
        "Clipping at both ends. Check the calibration area and the position of the ANR glass or film holder."
      )
    case (false, true):
      tr(
        "Một kênh màu gần 0 ở vùng phim đậm. Thử tăng độ sáng TIFF về mức gốc.",
        "A color channel is near zero in dense areas. If possible, raise the TIFF brightness toward the default."
      )
    case (true, false):
      tr(
        "Nền phim bão hòa kênh đỏ. Kiểm tra khe hiệu chuẩn hoặc giảm độ sáng TIFF khi quét lại.",
        "Red channel clipping in the film base. Check the calibration area or lower the TIFF brightness."
      )
    case (false, false):
      nil
    }
  }
}
