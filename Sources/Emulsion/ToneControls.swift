import SwiftUI

struct FilmInputControls: View {
  @Binding var adjust: Adjust

  var body: some View {
    HStack {
      Toggle(tr("Đảo âm bản", "Invert Negative"), isOn: $adjust.negative)
      Spacer()
      Toggle(tr("Đen trắng", "Black and White"), isOn: $adjust.monochrome)
        .help(
          tr(
            "Chuyển sang thang xám và bỏ qua cân bằng màu, độ bão hòa.",
            "Convert to grayscale and ignore color balance and saturation."))
    }
    if adjust.negative, let base = adjust.filmBase {
      HStack {
        Color(
          red: Double(base.red) / 65535, green: Double(base.green) / 65535,
          blue: Double(base.blue) / 65535
        )
        .frame(width: 18, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityHidden(true)
        Text(tr("Nền phim đã chọn", "Film Base Sampled"))
        Spacer()
        Button(tr("Tự động", "Auto")) { adjust.filmBase = nil }
      }
      .font(.caption).controlSize(.small)
      .help(
        tr(
          "RGB 16-bit · \(base.red) / \(base.green) / \(base.blue)",
          "16-bit RGB · \(base.red) / \(base.green) / \(base.blue)"))
    }
  }
}

struct ToneControls: View {
  @Binding var adjust: Adjust

  var body: some View {
    DisclosureGroup(tr("Mức sáng 16-bit", "16-bit Levels")) {
      VStack(alignment: .leading, spacing: 8) {
        level(tr("Điểm đen", "Black Point"), $adjust.blackPoint, range: 0...65534)
        level(tr("Điểm trắng", "White Point"), $adjust.whitePoint, range: 1...65535)
        AdjustmentSlider(tr("Tông trung gian", "Midtone"), $adjust.midtone, 0.2...5, reset: 1)
        Button(tr("Đặt lại mức sáng", "Reset Levels")) {
          var next = adjust
          next.blackPoint = 0
          next.whitePoint = 65535
          next.midtone = 1
          adjust = next
        }
      }
      .padding(.top, 6).controlSize(.small)
    }
    DisclosureGroup(tr("Làm nét", "Sharpening")) {
      VStack(alignment: .leading, spacing: 8) {
        Toggle(
          tr("Giữ hạt phim", "Protect Film Grain"),
          isOn: Binding(
            get: { adjust.grainAware == true }, set: { adjust.grainAware = $0 ? true : nil }))
        AdjustmentSlider(tr("Cường độ", "Amount"), $adjust.sharpness, 0...3, reset: 0)
        Stepper(
          tr("Bán kính   \(adjust.radius) px", "Radius   \(adjust.radius) px"),
          value: $adjust.radius, in: 1...8
        )
        .monospacedDigit()
        Text(
          tr(
            "Bán kính tính theo ảnh gốc. Ảnh xem trước chỉ thể hiện gần đúng độ nét.",
            "The radius uses full-resolution pixels. The preview only approximates sharpness.")
        )
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      .padding(.top, 6).controlSize(.small)
    }
  }

  private func level(_ name: String, _ value: Binding<Double>, range: ClosedRange<Double>)
    -> some View
  {
    let point = Binding<Double>(
      get: { value.wrappedValue },
      set: { candidate in
        guard candidate.isFinite else { return }
        let rounded = min(range.upperBound, max(range.lowerBound, candidate.rounded()))
        value.wrappedValue =
          range.lowerBound == 0
          ? min(rounded, adjust.whitePoint - 1)
          : max(rounded, adjust.blackPoint + 1)
      })
    return VStack(spacing: 2) {
      HStack {
        Text(name)
        Spacer()
        TextField(
          name, value: point, format: .number.grouping(.never).precision(.fractionLength(0))
        )
        .multilineTextAlignment(.trailing).monospacedDigit().frame(width: 64)
      }
      Slider(value: point, in: range) { Text(name) }.labelsHidden()
    }
  }

}
