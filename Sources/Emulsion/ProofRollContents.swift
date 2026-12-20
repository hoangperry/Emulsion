import SwiftUI

struct ProofRollContents: View {
  let roll: ProofRoll
  let title: String
  let update: (ProofRoll, String) -> Void
  @State private var editing = false
  @State private var draft = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      let first = roll.entries.first?.proof
      let kind = first?.negative == true ? tr("Âm bản", "Negative") : tr("Dương bản", "Positive")
      Text(
        "35 mm · " + kind
          + (first?.scannedEdges == true ? tr(" · Viền gốc", " · Scanned edges") : "")
      )
      .font(.headline)
      HStack {
        Text(title.isEmpty ? tr("Chưa có tiêu đề", "Untitled") : title)
          .lineLimit(2).font(.title3)
        Spacer()
        Button(tr("Đổi tên…", "Rename…")) {
          draft = title
          editing = true
        }
      }
      .alert(tr("Tiêu đề cuộn ghép", "Proof roll title"), isPresented: $editing) {
        TextField(tr("Tiêu đề", "Title"), text: $draft)
        Button(tr("Hủy", "Cancel"), role: .cancel) {}
        Button(tr("Lưu", "Save")) {
          update(ProofRoll(entries: roll.entries, label: roll.label), String(draft.prefix(128)))
        }
      }
      Text(
        tr(
          "Đã lưu bản xem trước trên máy. Mở dải phim khác rồi nhấn ⌘P để ghép tiếp.",
          "Previews saved on this Mac. Open another scan and press ⌘P to add more strips."
        )
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ForEach(roll.entries) { entry in
        strip(entry)
      }
      Divider()
      DeleteProofButton { update(ProofRoll(), "") }
    }
  }

  private func strip(_ entry: ProofRoll.Entry) -> some View {
    HStack(spacing: 10) {
      if let thumbnail = entry.proof.tiles.first?.image {
        picture(thumbnail).frame(width: 46, height: 36).background(Color.black)
      }
      VStack(alignment: .leading, spacing: 3) {
        Text(entry.name).lineLimit(1).truncationMode(.middle)
        if !entry.title.isEmpty { Text(entry.title).lineLimit(1).font(.caption) }
        Text(
          entry.numbers.map {
            String(format: "%02d", $0) + (roll.label.firstA == true ? "A" : "")
          }.joined(separator: "  ")
        )
        .font(.system(.caption, design: .monospaced)).foregroundStyle(amber)
        .fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      if roll.entries.count > 1 {
        Button {
          update(roll.removing(entry.id), title)
        } label: {
          Image(systemName: "minus.circle").frame(width: 24, height: 24)
        }.buttonStyle(.plain)
          .accessibilityLabel(tr("Gỡ dải ", "Remove strip ") + entry.name)
          .help(tr("Gỡ khỏi cuộn", "Remove from roll"))
      }
    }
  }
}

struct DeleteProofButton: View {
  let action: () -> Void
  @State private var confirming = false

  var body: some View {
    Button(tr("Xóa cuộn ghép…", "Delete proof roll…"), role: .destructive) {
      confirming = true
    }
    .confirmationDialog(
      tr("Xóa cuộn ghép đã lưu?", "Delete the saved proof roll?"),
      isPresented: $confirming, titleVisibility: .visible
    ) {
      Button(tr("Xóa cuộn ghép", "Delete proof roll"), role: .destructive, action: action)
      Button(tr("Hủy", "Cancel"), role: .cancel) {}
    } message: {
      Text(
        tr(
          "Xóa bản xem trước trên máy. Ảnh gốc và ảnh đã xuất được giữ nguyên.",
          "Removes the saved previews from this Mac. Originals and exported files are kept."))
    }
  }
}
