import SwiftUI

enum SlideMark {
  // The toolbar uses a top-left origin. Print headers flip their own coordinate system.
  static func draw(in context: CGContext, size: CGFloat, ink: CGColor) {
    context.saveGState()
    defer { context.restoreGState() }
    context.scaleBy(x: size / 100, y: size / 100)
    let frame = CGRect(x: 0, y: 0, width: 100, height: 100)
    let window = CGRect(x: 14, y: 20, width: 72, height: 48)
    context.addPath(CGPath(roundedRect: frame, cornerWidth: 13, cornerHeight: 13, transform: nil))
    context.clip()
    context.addRect(CGRect(x: 0, y: 0, width: 100, height: 80))
    context.addPath(CGPath(roundedRect: window, cornerWidth: 3, cornerHeight: 3, transform: nil))
    context.setFillColor(ink)
    context.fillPath(using: .evenOdd)
    context.setFillColor(CGColor(srgbRed: 0.84, green: 0.26, blue: 0.125, alpha: 1))
    context.fill(CGRect(x: 0, y: 86, width: 100, height: 14))
  }
}

struct Brand: View {
  var size: CGFloat = 20

  var body: some View {
    HStack(spacing: size * 0.32) {
      Canvas { graphics, bounds in
        graphics.withCGContext { context in
          SlideMark.draw(in: context, size: bounds.width, ink: CGColor(gray: 0.96, alpha: 1))
        }
      }
      .frame(width: size, height: size).accessibilityHidden(true)
      Text(verbatim: "Emulsion").font(.custom("HelveticaNeue-Bold", fixedSize: size * 0.91))
        .tracking(-size * 0.035)
    }.fixedSize()
  }
}

struct WorkspaceBar: View {
  let studio: Studio
  @Binding var columns: Int
  @Binding var showInspector: Bool

  var body: some View {
    HStack(spacing: 6) {
      tab(Studio.lightTable, tr("Bàn soi", "Light Table"), "rectangle.grid.3x2")
        .keyboardShortcut("1")
      tab(0, tr("Ảnh", "Image"), "photo").keyboardShortcut("2")
      tab(1, tr("So màu", "Color"), "circle.hexagongrid").keyboardShortcut("3")
      tab(2, tr("So tông", "Tone"), "circle.lefthalf.filled").keyboardShortcut("4")
      tab(3, tr("Dải phim", "Filmstrip"), "crop").keyboardShortcut("5")
      if studio.reference != nil || studio.mode == 4 {
        tab(4, tr("Bản lab", "Lab Scan"), "rectangle.split.2x1")
      }
      Spacer()
      if studio.mode == Studio.lightTable {
        Text(tr("Khung mỗi hàng", "Frames per row")).foregroundStyle(.secondary)
        Picker(tr("Khung mỗi hàng", "Frames per row"), selection: $columns) {
          ForEach([3, 4, 6], id: \.self) { n in Text("\(n)").tag(n) }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 106)
      } else {
        navigation
      }
    }
    .font(.system(size: 12, weight: .medium))
    .controlSize(.small).padding(.horizontal, 15).frame(height: 43)
    .background(Color(white: 0.136))
  }

  private func tab(_ mode: Int, _ title: String, _ symbol: String) -> some View {
    let active = studio.mode == mode
    return Button {
      studio.mode = mode
    } label: {
      Label(title, systemImage: symbol).labelStyle(.titleAndIcon).fixedSize()
        .foregroundStyle(active ? amber : .white.opacity(0.82))
        .padding(.horizontal, 10).frame(height: 27)
        .background(active ? amber.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 6))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }

  private var navigation: some View {
    HStack(spacing: 9) {
      Button {
        if studio.index > 0 { studio.index -= 1 }
      } label: {
        Image(systemName: "chevron.left").frame(width: 22, height: 24)
      }
      .keyboardShortcut("[")
      .disabled(studio.index == 0).accessibilityLabel(tr("Khung trước", "Previous frame"))
      Text(String(format: "%02d / %02d", studio.index + 1, studio.frames.count))
        .font(.system(size: 11, design: .monospaced))
      Button {
        if studio.index + 1 < studio.frames.count { studio.index += 1 }
      } label: {
        Image(systemName: "chevron.right").frame(width: 22, height: 24)
      }
      .keyboardShortcut("]")
      .disabled(studio.index + 1 >= studio.frames.count).accessibilityLabel(
        tr("Khung sau", "Next frame"))
      Divider().frame(height: 16)
      let title = tr("Hiện hoặc ẩn bảng chỉnh", "Show or hide inspector")
      Button {
        showInspector.toggle()
      } label: {
        Image(systemName: "sidebar.right").font(.body).frame(width: 26, height: 26)
          .foregroundStyle(showInspector ? amber : .primary)
      }.keyboardShortcut("i").accessibilityLabel(title).help(title)
    }.buttonStyle(.plain)
  }
}

struct BatchBar: View {
  let studio: Studio
  var body: some View {
    let count = studio.selectedIndices.count
    HStack(spacing: 14) {
      Image(systemName: "checkmark.circle.fill").foregroundStyle(amber)
      Text(
        tr(
          "Đã chọn \(count) / \(studio.frames.count)", "\(count) of \(studio.frames.count) selected"
        )
      )
      .monospacedDigit().fontWeight(.medium)
      Divider().frame(height: 15)
      Group {
        Button(tr("Tất cả", "All")) { studio.included = studio.frames.map { _ in true } }
        Button(tr("Chỉ khung đủ", "Full Frames Only")) {
          studio.included = studio.frames.map { !$0.partial }
        }
        Button(tr("Bỏ chọn", "None")) { studio.included = studio.frames.map { _ in false } }
      }.buttonStyle(.plain)
      Spacer()
      if studio.mode == Studio.lightTable {
        Text(tr("Bấm vào ảnh để chỉnh", "Click a frame to edit"))
          .foregroundStyle(.secondary).lineLimit(1)
      }
      Button {
        studio.panel = .contact
      } label: {
        Label(tr("Bảng ảnh…", "Contact Sheet…"), systemImage: "film")
          .labelStyle(.titleAndIcon)
      }.disabled(count == 0).keyboardShortcut("p")
    }
    .font(.system(size: 12)).padding(.horizontal, 20).frame(height: 43)
  }
}

struct Welcome: View {
  let studio: Studio
  var body: some View {
    let rail = Perforations(pitch: 25, paper: Color(white: 0.3))
    VStack(spacing: 0) {
      rail
      VStack(spacing: 15) {
        Brand(size: 56).padding(.bottom, 10)
        Text(
          tr(
            "Mở bản quét hoặc quét phim 35 mm, 120, 4×5 và 8×10.",
            "Open a scan or capture 35 mm, 120, 4×5 and 8×10 film.")
        )
        .foregroundStyle(.secondary)
        HStack(spacing: 12) {
          Button(tr("Mở TIFF / JPEG…", "Open TIFF / JPEG…")) { studio.open() }
            .buttonStyle(.borderedProminent)
          Button("Epson GT-X900…") { studio.scanning = true }
        }.controlSize(.large).padding(.top, 10)
      }.padding(.vertical, 65)
      rail
    }
    .frame(width: 650).background(Color(white: 0.055))
    .shadow(color: .black.opacity(0.26), radius: 18, y: 12)
    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(white: 0.145))
  }
}
