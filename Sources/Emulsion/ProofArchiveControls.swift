import SwiftUI

struct ProofLayoutControls: View {
  @Binding var style: ContactSheet.Style
  @Binding var fullRoll: Bool
  @Binding var showingRoll: Bool
  let count: Int

  var body: some View {
    ContactSheetPanel.proofField(tr("Kiểu trình bày", "Layout")) { name in
      Picker(name, selection: $style) {
        Text(tr("Dải phim", "Filmstrip")).tag(ContactSheet.Style.filmstrip)
        Text(tr("Cổ điển", "Classic")).tag(ContactSheet.Style.classic)
      }.labelsHidden()
    }
    if style == .filmstrip {
      ContactSheetPanel.proofField(tr("Cỡ bảng", "Sheet size")) { name in
        Picker(name, selection: $fullRoll) {
          Text(tr("Vừa ảnh", "Fit scans")).tag(false)
          Text(tr("Cả cuộn · 40", "Full roll · 40")).tag(true)
        }.labelsHidden()
      }
      if fullRoll && count > 0 {
        Picker(tr("Xem", "Preview"), selection: $showingRoll) {
          Text(tr("Dải này", "Current strip")).tag(false)
          Text(tr("Cuộn ghép", "Roll") + "  \(count)/40").tag(true)
        }.labelsHidden()
      }
    }
  }
}

struct ProofNumbering: View {
  @Bindable var studio: Studio
  let fullRoll: Bool
  let scannedEdges: Bool
  let indices: [Int]

  var body: some View {
    if fullRoll || !scannedEdges {
      HStack(alignment: .top, spacing: 12) {
        ContactSheetPanel.proofField(tr("Số đầu dải", "First frame")) { name in
          let first = Binding(
            get: { studio.filmLabel.first },
            set: { studio.filmLabel.first = min(99, max(0, $0)) })
          HStack(spacing: 4) {
            TextField(name, value: first, format: .number.grouping(.never))
              .multilineTextAlignment(.center).monospacedDigit().frame(width: 46)
            if studio.filmLabel.firstA == true { Text("A").monospaced() }
            Stepper(name, value: first, in: 0...99).labelsHidden()
          }
        }.fixedSize()
        ContactSheetPanel.proofField(tr("Đánh số", "Numbering")) { name in
          Picker(name, selection: $studio.filmLabel.descending) {
            Text(tr("Tăng dần", "Ascending")).tag(false)
            Text(tr("Giảm dần", "Descending")).tag(true)
          }.labelsHidden().controlSize(.small).frame(maxWidth: .infinity)
        }
      }
      if !fullRoll,
        indices.contains(where: {
          studio.filmLabel.exportNumber(at: $0, count: studio.frames.count) < 0
        })
      {
        Label(
          tr("Số khung nhỏ hơn 0 sẽ không được in.", "Frame numbers below zero will be omitted."),
          systemImage: "exclamationmark.triangle"
        ).font(.caption).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

extension ContactSheetPanel {
  static func proofField<Content: View>(_ name: String, @ViewBuilder content: (String) -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 6) {
      Text(name).font(.headline)
      content(name)
    }
  }
}

enum ProofCaption {
  static func description(
    scannedEdges: Bool, negative: Bool, hasPositive: Bool, hasNegative: Bool,
    style: ContactSheet.Style
  ) -> String {
    if scannedEdges {
      return tr(
        "Hiện cả khung và viền phim gốc, kể cả phần ngoài vùng cắt.",
        "Includes the entire exposure and scanned edges, even outside your crop.")
    }
    if !negative && hasNegative {
      return tr(
        "Giữ vùng cắt và màu đã chỉnh. Ảnh từ âm bản theo chiều dải phim.",
        "Keeps crops and color edits. Negatives follow the strip’s orientation.")
    }
    if !negative {
      return tr(
        "Giữ vùng cắt, chiều ảnh và màu đã chỉnh của từng khung.",
        "Includes each frame’s crop, orientation and color edits.")
    }
    if hasPositive {
      return tr(
        "Khung có dấu † là âm bản mô phỏng bằng cách đảo màu ảnh dương bản.",
        "Frames marked † are simulated negatives made by inverting a positive.")
    }
    if style == .filmstrip {
      return tr(
        "Giữ vùng cắt và chiều dải phim. Viền lấy màu từ nền phim.",
        "Keeps your crop and the strip’s orientation. Borders use the film base color.")
    }
    return tr(
      "Giữ màu âm bản gốc, vùng cắt và chiều ảnh của từng khung.",
      "Keeps the film mask, crop and orientation of each frame.")
  }
}
