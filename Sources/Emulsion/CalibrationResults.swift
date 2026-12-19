import SwiftUI

struct CalibrationResults: View {
  let session: CalibrationSession

  var body: some View {
    VStack(spacing: 6) {
      comparison
      if session.studio.job == nil, session.run != nil, !session.cancelled,
        session.samples.count == session.total
      {
        recommendation
      }
      Divider()
      if session.samples.indices.contains(session.selected) {
        detail(session.samples[session.selected])
      }
    }
  }

  private var comparison: some View {
    VStack(spacing: 4) {
      line(
        tr("Ảnh / Mức quét", "File / Setting"), tr("Rộng (px)", "Edge (px)"),
        tr("Đen", "Black"), tr("Trắng", "White"), tr("Dải sáng", "Span")
      ).font(.caption.weight(.medium)).foregroundStyle(.secondary)
      ScrollView {
        VStack(spacing: 1) {
          ForEach(session.samples.indices, id: \.self) { index in
            let sample = session.samples[index]
            let item = sample.reading
            let selected = index == session.selected
            Button {
              session.selected = index
            } label: {
              line(
                sample.label, width(item.width), percent(item.low), percent(item.high),
                percent(item.span)
              )
              .font(.callout.monospacedDigit()).frame(height: 22)
              .foregroundStyle(selected ? amber : Color.primary)
              .background(
                selected ? amber.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 4)
              )
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            .help(sample.label + " · " + sample.size)
          }
        }
      }.frame(height: min(138, CGFloat(session.samples.count) * 23))
      Text(
        tr(
          "Đen/trắng · tỉ lệ pixel gần 0/65535 ở ít nhất một kênh. Dải sáng · trung bình RGB từ P1 đến P99.",
          "Black/white · any channel near 0/65535. Span · mean RGB range from P1 to P99."
        )
      ).foregroundStyle(.secondary).font(.caption).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func line(
    _ label: String, _ edge: String, _ low: String, _ high: String, _ span: String
  ) -> some View {
    HStack(spacing: 5) {
      Text(label).lineLimit(1).truncationMode(.middle).frame(
        maxWidth: .infinity, alignment: .leading)
      Text(edge).frame(width: 68, alignment: .trailing)
      Text(low).frame(width: 64, alignment: .trailing)
      Text(high).frame(width: 64, alignment: .trailing)
      Text(span).frame(width: 64, alignment: .trailing)
    }.padding(.horizontal, 6)
  }

  private func width(_ value: Double?) -> String {
    value.map { String(format: "%.2f", $0) } ?? "—"
  }

  private func percent(_ value: Double) -> String {
    String(format: "%.2f%%", value * 100)
  }

  @ViewBuilder private var recommendation: some View {
    if let choice = session.suggestion {
      let focus = session.run == .focus
      let title = focus ? tr("lấy nét", "focus") : tr("độ sáng TIFF", "TIFF brightness")
      let unchanged = choice == (focus ? session.baseline?.focus : session.baseline?.brightness)
      HStack {
        Text(
          unchanged
            ? tr(
              "Giữ \(title) \(choice). Chưa có cải thiện rõ.",
              "Keep \(title) at \(choice). No clear gain.")
            : tr("Đề xuất \(title) \(choice).", "Suggested \(title) · \(choice)")
        ).foregroundStyle(amber)
        Spacer()
        Button(tr("Chọn mức này", "Use Suggestion")) {
          if focus { session.draft.focus = choice } else { session.draft.brightness = choice }
        }.controlSize(.small).disabled(
          choice == (focus ? session.draft.focus : session.draft.brightness))
      }.font(.callout)
        .help(
          focus
            ? tr(
              "Cần cải thiện hơn 5% so với mức hiện tại, hơn 3% so với mức kế và nét hơn ở ít nhất 5 ô.",
              "Requires over 5% gain, a 3% lead over the runner-up and sharper edges in at least five zones."
            )
            : tr(
              "Ưu tiên hạn chế mất chi tiết mỗi đầu đến 0,1% và giữ dải sáng rộng.",
              "Look for at most 0.1% clipping at each end and a wide tonal span."))
    } else {
      Text(
        tr(
          "Chưa đủ cơ sở đề xuất. Kiểm tra vùng quét và thiết lập rồi thử lại.",
          "No clear recommendation. Check the patch and settings, then try again.")
      ).font(.callout).foregroundStyle(amber)
    }
  }

  private func detail(_ sample: CalibrationSample) -> some View {
    let item = sample.reading
    return VStack(alignment: .leading, spacing: 7) {
      HStack {
        Text(tr("Độ nét · \(item.edges) cạnh", "Sharpness · \(item.edges) edges")).font(.headline)
        Spacer()
        Text(sample.size).font(.caption.monospaced()).foregroundStyle(.secondary)
      }
      HStack(spacing: 12) {
        picture(sample.preview).frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(.black.opacity(0.5))
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
          ForEach(0..<3, id: \.self) { row in
            GridRow {
              ForEach(0..<3, id: \.self) { col in
                let value = item.map[row * 3 + col]
                let stronger = (value ?? .infinity) <= (item.width ?? 0)
                Text(width(value)).font(.callout.monospacedDigit())
                  .frame(maxWidth: .infinity, maxHeight: .infinity)
                  .background(stronger ? Color.cyan.opacity(0.23) : Color.white.opacity(0.08))
                  .accessibilityLabel(
                    tr("Hàng \(row+1) cột \(col+1)", "Row \(row+1) column \(col+1)") + " "
                      + width(value))
              }
            }
          }
        }.frame(width: 202)
      }.frame(minHeight: 72, maxHeight: 148)
      Text(
        tr(
          "Bề rộng cạnh 10–90% kênh lục (px). Càng nhỏ càng nét. Dấu — là thiếu cạnh.",
          "Green 10–90% edge width in pixels. Smaller is sharper. A dash means too few edges.")
      ).foregroundStyle(.secondary)
      if item.uneven {
        Text(
          tr(
            "Nét không đều. Kiểm tra độ phẳng của phim và chi tiết trong cảnh.",
            "Uneven sharpness. Check film flatness and differences in scene detail.")
        ).foregroundStyle(amber)
      }
      if item.rings {
        Text(
          tr(
            "Có thể có vân Newton. Kiểm tra các dải màu đồng tâm ở tỉ lệ 1:1.",
            "Possible Newton rings. Inspect concentric color bands at 1:1.")
        ).foregroundStyle(amber)
      }
    }.font(.caption).frame(maxHeight: .infinity, alignment: .top)
  }
}
