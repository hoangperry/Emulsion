import SwiftUI

extension Studio {
  static let lightTable = 5

  func openFrame(_ position: Int) {
    guard frames.indices.contains(position) else { return }
    index = position
    mode = 0
  }

  func toggleExport(_ position: Int) {
    guard included.indices.contains(position) else { return }
    included[position].toggle()
  }

  var aspects: [CGFloat] {
    zip(frames, edits).map { frame, edit in
      let rect = strip?.outputRect(frame, edit: edit) ?? frame.rect.integral
      let ratio = max(1, rect.width) / max(1, rect.height)
      return min(2, max(0.6, edit.turns.isMultiple(of: 2) ? ratio : 1 / ratio))
    }
  }
}

struct RollLayout {
  let rows: [Range<Int>]
  let height: CGFloat
  let widths: [CGFloat]
  static let gap: CGFloat = 6

  init(ratios: [CGFloat], columns: Int, viewport: CGSize) {
    let count = ratios.count
    let step = max(1, columns)
    let groups = stride(from: 0, to: count, by: step).map { $0..<min($0 + step, count) }
    rows = groups
    let total = CGFloat(max(1, min(2, groups.count)))
    let heightLimit = max(94, (viewport.height - (total - 1) * 18) / total - 64)
    let limit =
      groups.map { row in
        let available = viewport.width - Self.gap * CGFloat(row.count - 1)
        return available / max(0.1, ratios[row].reduce(0, +))
      }.min() ?? 1
    let size = max(1, min(500, min(heightLimit, limit)).rounded(.down))
    height = size
    widths = ratios.map { ($0 * size).rounded(.down) }
  }

  func rowWidth(_ row: Range<Int>) -> CGFloat {
    widths[row].reduce(0, +) + Self.gap * CGFloat(max(0, row.count - 1))
  }
}

struct Perforations: View {
  let pitch: CGFloat
  let paper: Color
  var body: some View {
    Canvas { context, size in
      let count = max(1, Int((size.width / pitch).rounded()))
      let step = size.width / CGFloat(count)
      for i in 0..<count {
        let rect = CGRect(
          x: step * (CGFloat(i) + 0.25), y: size.height * 0.23,
          width: step * 0.5, height: size.height * 0.54)
        context.fill(Path(roundedRect: rect, cornerRadius: size.height * 0.09), with: .color(paper))
      }
    }
    .frame(height: pitch * 0.62)
    .accessibilityHidden(true)
  }
}

struct LightTable: View {
  let studio: Studio
  let columns: Int
  private let paper = Color(red: 0.914, green: 0.908, blue: 0.89)

  var body: some View {
    GeometryReader { geo in
      let size = CGSize(width: geo.size.width - 76, height: geo.size.height - 54)
      let layout = RollLayout(ratios: studio.aspects, columns: columns, viewport: size)
      let width = (layout.rows.map(layout.rowWidth).max() ?? 0) + 20
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 18) {
            ForEach(layout.rows, id: \.self) { row in
              FilmBand(studio: studio, layout: layout, row: row, width: width, paper: paper)
                .id(row)
            }
          }
          .frame(maxWidth: .infinity, minHeight: max(0, size.height))
          .padding(.vertical, 27)
        }
        .onAppear {
          if let row = layout.rows.first(where: { $0.contains(studio.index) }) {
            proxy.scrollTo(row, anchor: .center)
          }
        }
      }
    }
    .background(paper)
  }
}

private struct FilmBand: View {
  let studio: Studio
  let layout: RollLayout
  let row: Range<Int>
  let width: CGFloat
  let paper: Color
  @State private var previews: [CGImage] = []

  var body: some View {
    let rails = Perforations(pitch: min(30, max(13, layout.height * 0.19)), paper: paper)
    VStack(spacing: 0) {
      rails
      HStack(spacing: RollLayout.gap) {
        ForEach(row, id: \.self) { i in
          let offset = i - row.lowerBound
          let image = previews.indices.contains(offset) ? previews[offset] : nil
          FilmCell(
            studio: studio, index: i, preview: image, width: layout.widths[i], height: layout.height
          )
        }
      }
      rails
    }
    .frame(width: width)
    .background(Color(white: 0.055))
    .shadow(color: .black.opacity(0.18), radius: 3, y: 2)
    .task(id: row) {
      guard let strip = studio.strip, studio.frames.count >= row.upperBound else { return }
      do {
        let result = try await RenderPool.render(
          strip, frames: Array(studio.frames[row]), edits: Array(studio.edits[row]),
          size: 760, measure: false)
        try Task.checkCancellation()
        previews = result.map(\.image)
      } catch is CancellationError {} catch {
        if !Task.isCancelled { studio.error = error.localizedDescription }
      }
    }
  }
}

private struct FilmCell: View {
  let studio: Studio
  let index: Int
  let preview: CGImage?
  let width: CGFloat
  let height: CGFloat
  @State private var hovering = false

  var body: some View {
    if studio.thumbs.indices.contains(index), studio.included.indices.contains(index),
      studio.frames.indices.contains(index)
    {
      let active = studio.index == index
      let number = String(format: "%02d", index + 1)
      let label = tr("Khung \(number)", "Frame \(number)")
      VStack(spacing: 0) {
        Button {
          if studio.mode == Studio.lightTable {
            studio.openFrame(index)
          } else {
            studio.index = index
          }
        } label: {
          ZStack {
            Color.black
            if let image = preview ?? studio.thumbs[index] { picture(image) }
          }
          .frame(width: width, height: height)
          .overlay(
            Rectangle().strokeBorder(active ? amber : hovering ? .white : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityLabel(label).accessibilityAddTraits(active ? .isSelected : [])
        marker(number, label: label)
      }
    }
  }

  private func marker(_ number: String, label: String) -> some View {
    let included = studio.included[index]
    let action = included ? tr("Bỏ chọn", "Exclude") : tr("Chọn xuất", "Include")
    return Button {
      studio.toggleExport(index)
    } label: {
      HStack(spacing: 3) {
        Text(number).font(.system(size: 10, weight: .medium, design: .monospaced))
        if studio.frames[index].partial {
          Image(systemName: "exclamationmark.triangle").font(.system(size: 9))
            .help(tr("Khung thiếu mép", "Partial frame"))
        }
        Spacer(minLength: 0)
        Image(systemName: included ? "checkmark.circle.fill" : "circle").font(.system(size: 12))
      }
      .padding(.horizontal, 2).frame(width: width, height: 21)
      .foregroundStyle(included ? amber : .white.opacity(0.66)).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(action + " · " + label).help(action + " · " + label)
  }
}

struct FrameDock: View {
  let studio: Studio
  var body: some View {
    GeometryReader { geo in
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          HStack(spacing: 5) {
            let aspects = studio.aspects
            ForEach(aspects.indices, id: \.self) { i in
              FilmCell(
                studio: studio, index: i, preview: nil, width: max(55, aspects[i] * 63), height: 63
              )
              .id(i)
            }
          }
          .padding(.horizontal, 10)
          .frame(minWidth: geo.size.width)
        }
        .scrollIndicators(.hidden)
        .onChange(of: studio.index, initial: true) { _, index in
          proxy.scrollTo(index, anchor: .center)
        }
      }
    }
    .frame(height: 84).padding(.top, 6)
    .background(Color(white: 0.055))
  }
}
