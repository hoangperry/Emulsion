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
    try await changeBalance(indices: indices) { $0.balanced }
  }

  func changeBalance(indices: [Int], transform: (Adjust) -> Adjust) async throws {
    guard let strip, frames.count == edits.count, edits.count == thumbs.count,
      indices.allSatisfy(edits.indices.contains)
    else { throw CocoaError(.fileReadCorruptFile) }
    let original = edits
    let selection = included
    let regions = frames.map(\.rect)
    let session = id
    let label = filmLabel
    let affected = indices.filter { original[$0].negative && !original[$0].monochrome }
    guard !affected.isEmpty else { return }
    let values = affected.map { transform(original[$0]) }
    let images = try await RenderPool.thumbnails(
      strip, frames: affected.map { frames[$0] }, edits: values)
    try Task.checkCancellation()
    guard session == id, original == edits, selection == included, label == filmLabel,
      regions == frames.map(\.rect)
    else {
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
  @State private var locked: RollBalance?

  private enum Mode { case strip, roll, frame }

  private var balanceMode: Mode {
    guard studio.adjust.usesStripBalance else { return .frame }
    return studio.adjust.rollBalance == nil ? .strip : .roll
  }

  private func select(_ mode: Mode) {
    guard mode != balanceMode else { return }
    switch mode {
    case .roll: learn()
    case .strip where balanceMode == .roll:
      studio.start(tr("Đang khôi phục màu từng dải", "Restoring strip balance")) {
        try await studio.useStripAuto()
      }
    case .strip, .frame:
      var next = studio.adjust
      next.rollBalance = nil
      next.autoColor = mode == .strip
      studio.adjust = next
    }
  }

  var body: some View {
    if studio.adjust.negative && !studio.adjust.monochrome {
      VStack(alignment: .leading, spacing: 8) {
        Picker(
          tr("Cân màu", "Color Balance"), selection: Binding(get: { balanceMode }, set: select)
        ) {
          Text(tr("Auto cả dải", "Strip Auto")).tag(Mode.strip)
          if studio.initialAdjust.negative {
            Text(tr("Auto cả cuộn", "Roll Auto")).tag(Mode.roll)
          }
          Text(tr("Từng khung", "Per Frame")).tag(Mode.frame)
        }.pickerStyle(.segmented).labelsHidden()
          .help(
            tr(
              "Auto cả cuộn dùng các khung đã chọn trong Thư viện phim để cân màu cả dải đang mở. "
                + "Giữ chỉnh sửa và sáng tối riêng từng ảnh.",
              "Roll Auto learns from checked frames in the Film Library and balances the whole open strip, "
                + "keeping individual edits and tones."
            ))
        if studio.initialAdjust.negative {
          rollControls
        }
        HStack {
          Button {
            run([studio.index])
          } label: {
            Label(tr("Tự cân màu", "Auto Color"), systemImage: "wand.and.stars")
              .frame(maxWidth: .infinity)
          }
          .help(tr("Đặt lại màu và tông theo dải phim.", "Reset color and tone using the strip."))
          let selected = studio.selectedIndices.filter {
            studio.edits.indices.contains($0) && studio.edits[$0].negative
              && !studio.edits[$0].monochrome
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
      }.task(id: studio.panel == .library ? nil : studio.source) { await refreshLock() }
    }
    if studio.canUndoAuto {
      Button(tr("Hoàn tác cân màu", "Undo Auto Color"), systemImage: "arrow.uturn.backward") {
        studio.undoAuto()
      }.controlSize(.small)
    }
  }

  @ViewBuilder private var rollControls: some View {
    if let profile = studio.adjust.rollBalance, balanceMode == .roll {
      Text(
        tr(
          "\(profile.strips) dải · \(profile.frames) khung · Giữ chỉnh sửa từng ảnh",
          "\(profile.strips) strips · \(profile.frames) frames · Individual edits kept")
      )
      .foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
    }
    if balanceMode == .roll || locked != nil {
      HStack {
        if locked != nil {
          Button(tr("Mở khóa màu cuộn", "Unlock Roll"), systemImage: "lock.open") {
            setLock(nil)
          }.help(
            tr("Cho phép ước tính lại màu cuộn.", "Allow the roll balance to be recalculated."))
        } else if let profile = studio.adjust.rollBalance {
          Button(tr("Khóa màu cuộn", "Lock Roll"), systemImage: "lock") {
            setLock(profile)
          }.help(
            tr(
              "Lưu màu này trong Thư viện phim cho lần dùng Auto cả cuộn tiếp theo.",
              "Save this balance in the Film Library for future uses of Roll Auto."))
          Button(tr("Tính lại", "Recalculate")) { learn() }
        }
      }.controlSize(.small)
    }
  }

  private func refreshLock() async {
    locked = nil
    guard studio.panel != .library, let source = studio.source?.standardizedFileURL else { return }
    do {
      let result = try await Emulsion.background {
        try LibraryStore().read().first { roll in
          roll.strips.contains { $0.source == source }
        }?.lockedBalance
      }
      try Task.checkCancellation()
      locked = result
    } catch is CancellationError {
    } catch {
      // Opening and processing an image must still work if the library is unavailable.
      // The explicit Roll Auto action reports the underlying error.
      locked = nil
    }
  }

  private func setLock(_ value: RollBalance?) {
    studio.start(tr("Đang lưu màu cuộn", "Saving roll balance")) {
      try await studio.setRollLock(value)
      locked = value
    }
  }

  private func learn() {
    studio.start(tr("Đang cân màu cả cuộn", "Balancing the roll")) {
      try await studio.applyRollAuto()
      await refreshLock()
    }
  }

  private func run(_ indices: [Int]) {
    studio.start(tr("Đang cân màu phim", "Balancing negatives")) {
      try await studio.autoBalance(indices: indices)
    }
  }
}
