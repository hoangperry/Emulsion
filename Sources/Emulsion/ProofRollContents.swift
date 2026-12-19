import SwiftUI

struct ProofRollContents: View {
  let roll: ProofRoll
  let remove: (ProofRoll.Entry.ID) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      let first = roll.entries.first?.proof
      let kind = first?.negative == true ? tr("Âm bản", "Negative") : tr("Dương bản", "Positive")
      Text(kind + (first?.scannedEdges == true ? tr(" · Viền gốc", " · Scanned edges") : ""))
        .font(.headline)
      Text(
        tr(
          "Cuộn giữ các bản xem trước đến khi thoát app. Mở bản quét khác rồi nhấn ⌘P để ghép tiếp.",
          "Previews stay until you quit. Open another scan and press ⌘P to add more strips."
        )
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ForEach(roll.entries) { entry in
        HStack(spacing: 10) {
          if let thumbnail = entry.proof.tiles.first?.image {
            picture(thumbnail).frame(width: 46, height: 36).background(Color.black)
          }
          VStack(alignment: .leading, spacing: 3) {
            Text(entry.name).lineLimit(1).truncationMode(.middle)
            Text(
              entry.numbers.map {
                String(format: "%02d", $0) + (roll.label.firstA == true ? "A" : "")
              }.joined(separator: "  ")
            )
            .font(.system(.caption, design: .monospaced)).foregroundStyle(amber)
            .fixedSize(horizontal: false, vertical: true)
          }
          Spacer()
          Button {
            remove(entry.id)
          } label: {
            Image(systemName: "minus.circle").frame(width: 24, height: 24)
          }.buttonStyle(.plain)
            .accessibilityLabel(tr("Gỡ dải ", "Remove strip ") + entry.name)
            .help(tr("Gỡ khỏi cuộn", "Remove from roll"))
        }
      }
    }
  }

}
