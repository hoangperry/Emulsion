import SwiftUI

@main struct EmulsionApp: App {
  @State private var studio = Studio()

  init() {
    guard Scanner.isNativeProcess else { exit(EXIT_FAILURE) }
  }
  var body: some Scene {
    Window("Emulsion", id: "studio") {
      Workspace(studio: studio).preferredColorScheme(.dark).tint(amber)
        .frame(minWidth: 950, minHeight: 620)
        .onOpenURL { studio.load($0) }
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
      HStack(spacing: 16) {
        Image(systemName: "film.stack.fill").foregroundStyle(amber).font(.title2)
        Text("EMULSION").font(.headline).tracking(3)
        Divider().frame(height: 18)
        Text(studio.source?.lastPathComponent ?? "GT-X900  /  V700").lineLimit(1).foregroundStyle(
          .secondary)
        Spacer()
        Button("Quét phim", systemImage: "scanner") { studio.scanning = true }
        Button("Mở ảnh", systemImage: "folder") { studio.open() }.keyboardShortcut("o")
        Menu("Công thức") {
          Button("Lưu khung và chỉnh màu…") { studio.saveRecipe() }.keyboardShortcut("s")
          Button("Nạp từ JSON…") { studio.openRecipe() }
          Divider()
          Button("Khớp bản lab cùng khung…") { studio.matchReference() }
        }.fixedSize().disabled(studio.strip == nil)
        Menu("Xuất ảnh") {
          Button("Đã chọn (\(studio.selectedIndices.count)) · TIFF 16-bit") {
            studio.save(all: false, jpeg: false, selected: true)
          }.disabled(studio.selectedIndices.isEmpty)
          Button("Đã chọn (\(studio.selectedIndices.count)) · JPEG") {
            studio.save(all: false, jpeg: true, selected: true)
          }.disabled(studio.selectedIndices.isEmpty)
          Divider()
          Button("Khung này · TIFF 16-bit") { studio.save(all: false, jpeg: false) }
          Button("Cả dải · TIFF 16-bit") { studio.save(all: true, jpeg: false) }
          Button("Khung này · JPEG") { studio.save(all: false, jpeg: true) }
          Button("Cả dải · JPEG") { studio.save(all: true, jpeg: true) }
        }.fixedSize().disabled(studio.strip == nil)
      }.padding(16)
      Divider()
      if studio.strip != nil {
        HStack(spacing: 0) {
          VStack(spacing: 12) {
            Picker("Bản thử", selection: $studio.mode) {
              Text("Dải phim").tag(3)
              Text("Ảnh").tag(0)
              Text("So màu").tag(1)
              Text("So tông").tag(2)
              Text("Bản lab").tag(4)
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
          Text("Phòng tối số").font(.system(size: 36, weight: .medium, design: .serif))
          Text("Mở bản quét âm bản 48-bit hoặc quét trực tiếp một dải phim 35 mm.").foregroundStyle(
            .secondary)
          HStack {
            Button("Mở TIFF / JPEG…") { studio.open() }.buttonStyle(.borderedProminent)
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
        Button("Đóng", role: .cancel) {}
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
              Text("Bản lab")
            }
          }
          HStack {
            Button("So mẫu khác…") { studio.matchReference() }
            if let original = studio.prior {
              Button("Hoàn tác khớp màu") {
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
          Text("So khớp với bản quét cùng cảnh").font(.title2)
          Text("Ước lượng chiều ảnh và thay chỉnh màu của khung hiện tại.").foregroundStyle(
            .secondary)
          Button("Chọn ảnh lab…") { studio.matchReference() }.buttonStyle(.borderedProminent)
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
          }.buttonStyle(.plain).accessibilityLabel("Khung \(i+1)")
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
        Button("Huỷ") { studio.job?.cancel() }
      }
      .padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
  }
}
extension Strip {
  var scanWarning: String? {
    switch (clippedBase, clippedShadows) {
    case (true, true):
      "Mất chi tiết ở cả hai đầu dải sáng. Kiểm tra khe hiệu chuẩn và vị trí kính ANR."
    case (false, true):
      "Dải phim có kênh màu gần 0 ở vùng đậm. Thử tăng độ sáng TIFF về mức gốc."
    case (true, false):
      "Nền phim bão hòa kênh đỏ. Kiểm tra khe hiệu chuẩn hoặc giảm độ sáng TIFF khi quét lại."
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
          Text("KHUNG  \(studio.index+1) / \(studio.frames.count)").tracking(1.6).foregroundStyle(
            amber)
          Spacer()
          Button {
            studio.adjust.turns = (studio.adjust.turns + 1) % 4
          } label: {
            Image(systemName: "rotate.right")
          }.help("Xoay 90°")
        }
        if studio.frames[studio.index].partial {
          Text("Khung có thể thiếu mép").foregroundStyle(amber)
        }
        if let warning = studio.strip?.scanWarning {
          Label(warning, systemImage: "exclamationmark.triangle")
            .font(.caption).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
        }
        if let graph = studio.histogram { LevelsGraph(data: graph) }
        Toggle(
          "Chọn xuất hàng loạt",
          isOn: Binding(
            get: {
              studio.included.indices.contains(studio.index) && studio.included[studio.index]
            },
            set: { studio.included[studio.index] = $0 }))
        HStack {
          Button("Tất cả") { studio.included = studio.frames.map { _ in true } }
          Button("Chỉ khung đủ") { studio.included = studio.frames.map { !$0.partial } }
          Button("Bỏ chọn") { studio.included = studio.frames.map { _ in false } }
        }.controlSize(.small)
        Divider()
        Toggle("Đảo âm bản", isOn: $studio.adjust.negative)
        Toggle("Lật ngang", isOn: $studio.adjust.mirrored)
        ToneControls(adjust: $studio.adjust)
        Picker("Vùng", selection: $studio.adjust.zone) {
          Text("Toàn ảnh").tag(0)
          Text("Tối").tag(1)
          Text("Trung").tag(2)
          Text("Sáng").tag(3)
        }
        if studio.mode == 1 || studio.mode == 2 {
          control("Bước so sánh", $studio.step, 0.02...0.4)
        }
        Divider()
        control("Phơi sáng", $studio.adjust.exposure, -3...3)
        control("Tương phản", $studio.adjust.contrast, 0.2...2)
        if !studio.adjust.monochrome {
          control("Bão hòa", $studio.adjust.saturation, 0...2)
          Divider()
          control("Đỏ    /    Cyan", $studio.adjust.cyan, -1...1)
          control("Lục    /    Magenta", $studio.adjust.magenta, -1...1)
          control("Lam    /    Vàng", $studio.adjust.yellow, -1...1)
        }
        Toggle("Giảm bụi điểm", isOn: $studio.adjust.dust)
        DisclosureGroup("Vùng cắt") { crop }
        Button("Đồng bộ chỉnh màu cả dải") {
          studio.start("Đang đồng bộ cả dải") { try await studio.syncColors() }
        }
        Button("Đặt lại màu và chiều") {
          studio.adjust = Adjust(negative: studio.adjust.negative)
        }
        Text(studio.timing).font(.caption).foregroundStyle(.secondary)
        Text("sRGB  •  Màu ước tính, chưa hiệu chuẩn").font(.caption).foregroundStyle(.secondary)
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
            ["Trái", "Trên", "Phải", "Dưới"][k],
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
