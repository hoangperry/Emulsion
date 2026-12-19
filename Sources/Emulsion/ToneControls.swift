import SwiftUI

struct ToneControls: View {
  @Binding var adjust: Adjust

  var body: some View {
    Toggle("Đen trắng", isOn: $adjust.monochrome)
      .help("Chuyển sang thang xám và bỏ qua cân màu, bão hòa.")
    if adjust.negative, let base = adjust.filmBase {
      HStack {
        Color(
          red: Double(base.red) / 65535, green: Double(base.green) / 65535,
          blue: Double(base.blue) / 65535
        )
        .frame(width: 18, height: 14).clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityHidden(true)
        Text("Nền phim đã chọn")
        Spacer()
        Button("Tự động") { adjust.filmBase = nil }
      }
      .font(.caption).controlSize(.small)
      .help("RGB 16-bit · \(base.red) / \(base.green) / \(base.blue)")
    }
    DisclosureGroup("Mức sáng 16-bit") {
      VStack(alignment: .leading, spacing: 8) {
        level("Điểm đen", $adjust.blackPoint, range: 0...65534)
        level("Điểm trắng", $adjust.whitePoint, range: 1...65535)
        slider("Tông trung gian", $adjust.midtone, range: 0.2...5)
        Button("Đặt lại mức sáng") {
          var next = adjust
          next.blackPoint = 0
          next.whitePoint = 65535
          next.midtone = 1
          adjust = next
        }
      }
      .padding(.top, 6).controlSize(.small)
    }
    DisclosureGroup("Làm nét") {
      VStack(alignment: .leading, spacing: 8) {
        slider("Cường độ", $adjust.sharpness, range: 0...3)
        Stepper("Bán kính   \(adjust.radius) px", value: $adjust.radius, in: 1...8)
          .monospacedDigit()
        Text("Bán kính tính theo ảnh gốc. Ảnh xem trước chỉ thể hiện gần đúng độ nét.")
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

  private func slider(_ name: String, _ value: Binding<Double>, range: ClosedRange<Double>)
    -> some View
  {
    VStack(spacing: 2) {
      HStack {
        Text(name)
        Spacer()
        Text(value.wrappedValue, format: .number.precision(.fractionLength(2)))
          .monospacedDigit().foregroundStyle(.secondary)
      }
      Slider(value: value, in: range) { Text(name) }.labelsHidden()
    }
  }
}
