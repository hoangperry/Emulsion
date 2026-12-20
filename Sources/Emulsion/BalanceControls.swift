import SwiftUI

/// One reversible action. A newer edit or crop must never be lost to a stale undo.
struct AutoUndo {
  let before: [Adjust]
  let after: [Adjust]
  let thumbnails: [CGImage?]
  let regions: [CGRect]
}

extension Studio {
  var dimensions: String {
    guard frames.indices.contains(index) else { return "" }
    let area = strip?.outputRect(frames[index], edit: adjust) ?? frames[index].rect.integral
    let rotated = !adjust.turns.isMultiple(of: 2)
    let width = Int(rotated ? area.height : area.width)
    let height = Int(rotated ? area.width : area.height)
    let size: String
    if adjust.whiteFrame == true {
      guard let framed = WhiteFrame.dimensions(width: width, height: height) else {
        return tr(
          "Ảnh có viền quá lớn. Hãy cắt bớt hoặc tắt viền trắng.",
          "Framed photo too large. Crop the image or turn off the white frame.")
      }
      size = "\(framed.width) × \(framed.height) px"
    } else {
      size = "\(width) × \(height) px"
    }
    guard let dpi = strip?.image.dpi else { return size }
    let x = Int((rotated ? dpi.y : dpi.x).rounded())
    let y = Int((rotated ? dpi.x : dpi.y).rounded())
    return size + (x == y ? "   ·   \(x) dpi" : "   ·   \(x) × \(y) dpi")
  }

  var canUndoAuto: Bool {
    guard let autoUndo else { return false }
    return autoUndo.after == edits && autoUndo.regions == frames.map(\.rect)
  }

  func undoAuto() {
    guard canUndoAuto, let autoUndo else { return }
    edits = autoUndo.before
    thumbs = autoUndo.thumbnails
    resetComparison()
  }

  func autoBalance(indices: [Int]) async throws {
    guard let strip, frames.count == edits.count, edits.count == thumbs.count,
      indices.allSatisfy(edits.indices.contains)
    else { throw CocoaError(.fileReadCorruptFile) }
    let original = edits
    let regions = frames.map(\.rect)
    let session = id
    let affected = indices.filter { original[$0].negative && !original[$0].monochrome }
    guard !affected.isEmpty else { return }
    let values = affected.map { original[$0].balanced }
    let images = try await RenderPool.thumbnails(
      strip, frames: affected.map { frames[$0] }, edits: values)
    try Task.checkCancellation()
    guard session == id, original == edits, regions == frames.map(\.rect) else {
      throw CancellationError()
    }
    var next = original
    var previews = thumbs
    for (offset, i) in affected.enumerated() {
      next[i] = values[offset]
      previews[i] = images[offset]
    }
    guard next != original else { return }
    let undo = AutoUndo(before: original, after: next, thumbnails: thumbs, regions: regions)
    resetComparison()
    edits = next
    thumbs = previews
    autoUndo = undo
    mode = 0
  }
}

struct BalanceControls: View {
  @Bindable var studio: Studio

  var body: some View {
    if studio.adjust.negative && !studio.adjust.monochrome {
      VStack(alignment: .leading, spacing: 8) {
        let automatic = Binding(
          get: { studio.adjust.usesStripBalance },
          set: { studio.adjust.autoColor = $0 })
        Picker(tr("Cân màu", "Color Balance"), selection: automatic) {
          Text(tr("Auto cả dải", "Strip Auto")).tag(true)
          Text(tr("Từng khung", "Per Frame")).tag(false)
        }.pickerStyle(.segmented).labelsHidden()
          .help(
            studio.adjust.usesStripBalance
              ? tr(
                "Chung màu nền phim, riêng sáng tối từng khung.",
                "Shared film balance, individual frame tones.")
              : tr(
                "Ước tính màu từ riêng khung này.",
                "Balance estimated from this frame.")
          )
        HStack {
          Button {
            run([studio.index])
          } label: {
            Label(tr("Tự cân màu", "Auto Color"), systemImage: "wand.and.stars")
              .frame(maxWidth: .infinity)
          }
          .help(tr("Đặt lại màu và tông theo dải phim.", "Reset color and tone using the strip."))
          let selected = studio.selectedIndices.filter {
            studio.edits[$0].negative && !studio.edits[$0].monochrome
          }
          Button {
            run(selected)
          } label: {
            Text(tr("Đã chọn (\(selected.count))", "Selected (\(selected.count))"))
              .monospacedDigit().frame(maxWidth: .infinity)
          }
          .disabled(selected.isEmpty)
          .help(
            tr(
              "Tự cân màu các âm bản màu đã chọn.",
              "Reset selected color negatives to Strip Auto."))
        }.controlSize(.small)
      }
    }
    if studio.canUndoAuto {
      Button(tr("Hoàn tác cân màu", "Undo Auto Color"), systemImage: "arrow.uturn.backward") {
        studio.undoAuto()
      }.controlSize(.small)
    }
  }

  private func run(_ indices: [Int]) {
    studio.start(tr("Đang cân màu phim", "Balancing negatives")) {
      try await studio.autoBalance(indices: indices)
    }
  }
}
