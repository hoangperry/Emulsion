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
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "film.stack.fill").foregroundStyle(amber).font(.title2)
        Text("EMULSION").font(.headline).tracking(3).fixedSize()
        Divider().frame(height: 18)
        Text(studio.source?.lastPathComponent ?? "GT-X900  /  V700").lineLimit(1).foregroundStyle(
          .secondary)
        Spacer()
        LanguageMenu()
        Button(tr("Quét phim", "Scan Film"), systemImage: "scanner") { studio.scanning = true }
        Button(tr("Mở ảnh", "Open Image"), systemImage: "folder") { studio.open() }
          .keyboardShortcut("o")
        Menu(tr("Công thức", "Recipe")) {
          Button(tr("Lưu khung và chỉnh màu…", "Save Frames and Adjustments…")) {
            studio.saveRecipe()
          }.keyboardShortcut("s")
          Button(tr("Nạp từ JSON…", "Load from JSON…")) { studio.openRecipe() }
          Divider()
          Button(tr("Khớp bản lab cùng khung…", "Match Lab Scan…")) { studio.matchReference() }
        }.fixedSize().disabled(studio.strip == nil)
        ProfileMenu(studio: studio)
        Menu(tr("Xuất ảnh", "Export")) {
          let count = studio.selectedIndices.count
          Button(tr("Đã chọn (\(count)) · TIFF 16-bit", "Selected (\(count)) · 16-bit TIFF")) {
            studio.save(all: false, jpeg: false, selected: true)
          }.disabled(count == 0)
          Button(tr("Đã chọn (\(count)) · JPEG", "Selected (\(count)) · JPEG")) {
            studio.save(all: false, jpeg: true, selected: true)
          }.disabled(count == 0)
          Divider()
          Button(tr("Khung này · TIFF 16-bit", "Current Frame · 16-bit TIFF")) {
            studio.save(all: false, jpeg: false)
          }
          Button(tr("Cả dải · TIFF 16-bit", "Entire Strip · 16-bit TIFF")) {
            studio.save(all: true, jpeg: false)
          }
          Button(tr("Khung này · JPEG", "Current Frame · JPEG")) {
            studio.save(all: false, jpeg: true)
          }
          Button(tr("Cả dải · JPEG", "Entire Strip · JPEG")) { studio.save(all: true, jpeg: true) }
        }.fixedSize().disabled(studio.strip == nil)
      }.padding(16)
      Divider()
      if studio.strip != nil {
        HStack(spacing: 0) {
          VStack(spacing: 12) {
            Picker(tr("Bản thử", "Preview"), selection: $studio.mode) {
              Text(tr("Dải phim", "Filmstrip")).tag(3)
              Text(tr("Ảnh", "Image")).tag(0)
              Text(tr("So màu", "Color")).tag(1)
              Text(tr("So tông", "Tone")).tag(2)
              Text(tr("Bản lab", "Lab Scan")).tag(4)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 455)
            viewer.frame(maxWidth: .infinity, maxHeight: .infinity)
            filmstrip
          }.padding(14).background(Color(white: 0.065))
          Divider()
          Inspector(studio: studio).frame(width: 284)
        }
      } else {
        VStack(spacing: 20) {
          Image(systemName: "camera.filters").font(.system(size: 58, weight: .light))
            .foregroundStyle(amber)
          Text(tr("Phòng tối số", "Digital Darkroom")).font(
            .system(size: 36, weight: .medium, design: .serif))
          Text(
            tr(
              "Mở bản quét âm bản 48-bit hoặc quét trực tiếp một dải phim 35 mm.",
              "Open a 48-bit negative scan or scan a strip of 35 mm film.")
          ).foregroundStyle(
            .secondary)
          HStack {
            Button(tr("Mở TIFF / JPEG…", "Open TIFF / JPEG…")) { studio.open() }.buttonStyle(
              .borderedProminent)
            Button("Epson GT-X900…") { studio.scanning = true }
          }.controlSize(.large)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.065))
      }
    }.disabled(studio.job != nil).overlay { if !studio.scanning { Busy(studio: studio) } }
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
      ProofView(image: image)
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
  var filmstrip: some View {
    ScrollView(.horizontal) {
      HStack(spacing: 10) {
        ForEach(studio.thumbs.indices, id: \.self) { i in
          Button {
            studio.index = i
          } label: {
            HStack(spacing: 6) {
              if let thumb = studio.thumbs[i] { picture(thumb).frame(width: 54, height: 68) }
              VStack {
                Text(String(format: "%02d", i + 1)).monospacedDigit()
                if studio.included[i] {
                  Image(systemName: "checkmark.circle.fill").foregroundStyle(amber)
                }
                if studio.frames[i].partial {
                  Image(systemName: "exclamationmark.triangle").foregroundStyle(amber)
                }
              }
            }.padding(6).background(.white.opacity(0.04))
              .overlay(Rectangle().stroke(studio.index == i ? amber : .clear, lineWidth: 2))
          }.buttonStyle(.plain).accessibilityLabel(tr("Khung \(i+1)", "Frame \(i+1)"))
        }
      }
    }.frame(height: 86)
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

struct Inspector: View {
  @Bindable var studio: Studio
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 11) {
        HStack {
          Text(
            tr(
              "KHUNG  \(studio.index+1) / \(studio.frames.count)",
              "FRAME  \(studio.index+1) / \(studio.frames.count)")
          ).tracking(1.6).foregroundStyle(
            amber)
          Spacer()
          let rotate = tr("Xoay phải 90°", "Rotate 90° Clockwise")
          Button {
            studio.adjust.turns = (studio.adjust.turns + 1) % 4
          } label: {
            Image(systemName: "rotate.right")
          }.help(rotate).accessibilityLabel(rotate)
        }
        if studio.frames[studio.index].partial {
          Text(tr("Khung có thể thiếu mép", "This frame may be incomplete.")).foregroundStyle(amber)
        }
        if let warning = studio.strip?.scanWarning {
          Label(warning, systemImage: "exclamationmark.triangle")
            .font(.caption).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
        }
        if let graph = studio.histogram { LevelsGraph(data: graph) }
        Toggle(
          tr("Chọn xuất hàng loạt", "Include in Batch Export"),
          isOn: Binding(
            get: {
              studio.included.indices.contains(studio.index) && studio.included[studio.index]
            },
            set: { studio.included[studio.index] = $0 }))
        HStack {
          Button(tr("Tất cả", "All")) { studio.included = studio.frames.map { _ in true } }
          Button(tr("Chỉ khung đủ", "Full Frames Only")) {
            studio.included = studio.frames.map { !$0.partial }
          }
          Button(tr("Bỏ chọn", "None")) { studio.included = studio.frames.map { _ in false } }
        }.controlSize(.small)
        Divider()
        Toggle(tr("Đảo âm bản", "Invert Negative"), isOn: $studio.adjust.negative)
        Toggle(tr("Lật ngang", "Flip Horizontally"), isOn: $studio.adjust.mirrored)
        ToneControls(adjust: $studio.adjust)
        Picker(tr("Vùng", "Range"), selection: $studio.adjust.zone) {
          Text(tr("Toàn ảnh", "Whole Image")).tag(0)
          Text(tr("Tối", "Shadows")).tag(1)
          Text(tr("Trung gian", "Midtones")).tag(2)
          Text(tr("Sáng", "Highlights")).tag(3)
        }
        if studio.mode == 1 || studio.mode == 2 {
          control(tr("Bước so sánh", "Comparison Step"), $studio.step, 0.02...0.4)
        }
        Divider()
        control(tr("Phơi sáng", "Exposure"), $studio.adjust.exposure, -3...3)
        control(tr("Tương phản", "Contrast"), $studio.adjust.contrast, 0.2...2)
        if !studio.adjust.monochrome {
          control(tr("Bão hòa", "Saturation"), $studio.adjust.saturation, 0...2)
          Divider()
          control(tr("Đỏ    /    Cyan", "Red    /    Cyan"), $studio.adjust.cyan, -1...1)
          control(
            tr("Lục    /    Magenta", "Green    /    Magenta"), $studio.adjust.magenta, -1...1)
          control(tr("Lam    /    Vàng", "Blue    /    Yellow"), $studio.adjust.yellow, -1...1)
        }
        Toggle(tr("Giảm đốm bụi", "Reduce Dust Spots"), isOn: $studio.adjust.dust)
        DisclosureGroup(tr("Vùng cắt", "Crop")) { crop }
        Button(tr("Áp dụng màu cho cả dải", "Apply Color to Entire Strip")) {
          studio.start(tr("Đang áp dụng màu cho cả dải", "Applying color to the entire strip")) {
            try await studio.syncColors()
          }
        }
        Button(tr("Đặt lại màu và chiều ảnh", "Reset Color and Orientation")) {
          studio.adjust = Adjust(negative: studio.adjust.negative)
        }
        Text(studio.timing).font(.caption).foregroundStyle(.secondary)
        Text(tr("sRGB  •  Màu ước tính, chưa hiệu chuẩn", "sRGB  •  Estimated color, uncalibrated"))
          .font(.caption).foregroundStyle(.secondary)
      }.padding(18)
    }
  }
  @ViewBuilder var crop: some View {
    if let strip = studio.strip {
      let i = studio.index
      let rect = studio.frames[i].rect
      let w = Double(strip.image.width)
      let h = Double(strip.image.height)
      ForEach(0..<4, id: \.self) { k in
        let v = [rect.minX, rect.minY, rect.maxX, rect.maxY][k]
        let lo = [0, 0, rect.minX + 1, rect.minY + 1][k]
        let hi = [rect.maxX - 1, rect.maxY - 1, w, h][k]
        if hi > lo {
          control(
            [tr("Trái", "Left"), tr("Trên", "Top"), tr("Phải", "Right"), tr("Dưới", "Bottom")][k],
            Binding(
              get: { v },
              set: { n in
                var edges = [rect.minX, rect.minY, rect.maxX, rect.maxY]
                edges[k] = n.rounded()
                studio.frames[i].rect = CGRect(
                  x: edges[0], y: edges[1], width: edges[2] - edges[0], height: edges[3] - edges[1])
              }), Double(lo)...Double(hi))
        }
      }
    }
  }
  func control(
    _ name: String, _ value: Binding<Double>, _ range: ClosedRange<Double>
  ) -> some View {
    VStack(spacing: 2) {
      HStack {
        Text(name)
        Spacer()
        Text(value.wrappedValue, format: .number.precision(.fractionLength(2))).monospacedDigit()
          .foregroundStyle(.secondary)
      }
      Slider(value: value, in: range) { Text(name) }.labelsHidden().controlSize(.small)
    }
  }
}
