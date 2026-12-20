import SwiftUI

enum LoupeGeometry {
  static func original(_ edit: Adjust) -> Adjust {
    Adjust(turns: edit.turns, mirrored: edit.mirrored, negative: false, fullBorder: edit.fullBorder)
  }

  static func point(_ position: CGPoint, size: CGSize, in canvas: CGSize) -> CGPoint? {
    guard min(size.width, size.height, canvas.width, canvas.height) > 0 else { return nil }
    let factor = min(canvas.width / size.width, canvas.height / size.height)
    let x = (position.x - canvas.width / 2) / (size.width * factor) + 0.5
    let y = (position.y - canvas.height / 2) / (size.height * factor) + 0.5
    guard (0...1).contains(x), (0...1).contains(y) else { return nil }
    return CGPoint(x: x, y: y)
  }
}

struct LoupeOverlay: ViewModifier {
  let image: CGImage
  let enabled: Bool
  let zoom: Double
  @State private var cursor: CGPoint?

  func body(content: Content) -> some View {
    content.overlay {
      if enabled {
        GeometryReader { proxy in
          let bounds = proxy.size
          let size = CGSize(width: image.width, height: image.height)
          ZStack(alignment: .topLeading) {
            Color.clear.contentShape(Rectangle())
            if let cursor, let point = LoupeGeometry.point(cursor, size: size, in: bounds) {
              let factor = zoom * min(bounds.width / size.width, bounds.height / size.height)
              let diameter = min(235, min(bounds.width, bounds.height))
              let radius = diameter / 2
              Image(decorative: image, scale: 1).resizable().interpolation(.high)
                .frame(width: size.width * factor, height: size.height * factor)
                .position(
                  x: radius + (0.5 - point.x) * size.width * factor,
                  y: radius + (0.5 - point.y) * size.height * factor
                )
                .frame(width: diameter, height: diameter)
                .background(.black).clipShape(Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.88), lineWidth: 2))
                .overlay(Circle().strokeBorder(.black.opacity(0.75), lineWidth: 0.8).padding(2))
                .shadow(color: .black.opacity(0.55), radius: 12, y: 5)
                .position(
                  x: min(bounds.width - radius, max(radius, cursor.x)),
                  y: min(bounds.height - radius, max(radius, cursor.y))
                )
                .allowsHitTesting(false)
            }
          }
          .onContinuousHover { phase in
            switch phase {
            case .active(let location): cursor = location
            case .ended: cursor = nil
            }
          }
          .onAppear { cursor = CGPoint(x: bounds.width / 2, y: bounds.height / 2) }
        }
      }
    }
  }
}

struct FilmLoupePanel: View {
  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var index: Int
  @State private var zoom = 4.0
  @State private var negative = false
  @State private var preview: CGImage?
  @State private var failure: String?
  init(studio: Studio) {
    self.studio = studio
    _index = State(initialValue: studio.index)
  }

  var body: some View {
    VStack(spacing: 14) {
      HStack(spacing: 16) {
        Label(tr("Kính lúp", "Film Loupe"), systemImage: "magnifyingglass").font(.headline)
        Spacer()
        Toggle(tr("Âm bản gốc", "Original Negative"), isOn: $negative).toggleStyle(.button)
          .disabled(!studio.initialAdjust.negative)
        Picker(tr("Độ phóng đại", "Magnification"), selection: $zoom) {
          ForEach([2.0, 4.0, 8.0], id: \.self) { Text("\(Int($0))×").tag($0) }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 150)
        Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
      ZStack {
        Color(white: 0.055)
        if let preview {
          picture(preview).modifier(LoupeOverlay(image: preview, enabled: true, zoom: zoom))
        } else if let failure {
          Text(failure).foregroundStyle(amber)
        } else {
          ProgressView()
        }
      }
      HStack {
        Button {
          index -= 1
        } label: {
          Label(tr("Trước", "Previous"), systemImage: "chevron.left")
        }.disabled(index == 0).keyboardShortcut(.leftArrow, modifiers: [])
        Text("\(index+1) / \(studio.frames.count)").monospacedDigit()
        Button {
          index += 1
        } label: {
          Label(tr("Sau", "Next"), systemImage: "chevron.right")
        }.disabled(index + 1 >= studio.frames.count).keyboardShortcut(.rightArrow, modifiers: [])
        Spacer()
        Text(tr("Rê chuột để soi ảnh", "Move the pointer to inspect the frame")).foregroundStyle(
          .secondary)
        if let preview {
          Text("\(preview.width) × \(preview.height) px").font(.caption.monospaced())
        }
      }
    }
    .padding(18).frame(width: 900, height: 610)
    .background(Color(white: 0.12)).preferredColorScheme(.dark)
    .task(id: index * 2 + (negative ? 1 : 0)) { await load() }
  }

  private func load() async {
    preview = nil
    failure = nil
    guard let strip = studio.strip, studio.frames.indices.contains(index),
      studio.edits.indices.contains(index)
    else { return }
    let frame = studio.frames[index]
    let edit = studio.edits[index]
    let settings = negative ? LoupeGeometry.original(edit) : edit
    let area = strip.outputRect(frame, edit: settings)
    let limit = area.width * area.height > 32_000_000 ? 5600 : 0
    do {
      let image = try await Emulsion.background {
        try RasterIO.cgImage(
          ColorEngine.render(strip, frame: frame, adjust: settings, maxSide: limit))
      }
      try Task.checkCancellation()
      preview = image
    } catch {
      if !Task.isCancelled { failure = error.localizedDescription }
    }
  }
}
