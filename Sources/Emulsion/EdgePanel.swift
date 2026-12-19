import SwiftUI

struct EdgePanel: View {
  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var label = FilmLabel()
  @State private var first = ""
  @State private var barcode = ""

  private var result: FilmLabel? {
    let value = first.uppercased()
    let suffix = value.hasSuffix("A")
    let digits = value.dropLast(suffix ? 1 : 0)
    guard (1...2).contains(digits.count), digits.allSatisfy({ $0.isASCII && $0.isNumber }),
      let number = Int(digits)
    else { return nil }
    if !barcode.isEmpty {
      let parts = barcode.split(separator: "-", omittingEmptySubsequences: false)
      guard parts.count == 2, let product = Int(parts[0]), let generation = Int(parts[1]),
        (1...127).contains(product), (0...15).contains(generation)
      else { return nil }
    }
    var valueLabel = label
    valueLabel.first = number
    valueLabel.firstA = suffix ? true : nil
    valueLabel.dxCode = barcode.isEmpty ? nil : barcode
    return valueLabel.isValid ? valueLabel : nil
  }

  private func load(_ value: FilmLabel) {
    label = value
    first = String(value.first) + value.suffix(at: 0)
    barcode = value.dxCode ?? ""
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Text(tr("Đọc mép phim", "Film Edge Reader")).font(.title2.bold())
        Spacer()
        Button(tr("Đọc lại", "Read Again")) {
          studio.readFilmEdges(automatic: false)
        }.disabled(studio.readingEdges || !studio.allowEdgeReading)
      }
      details
      Divider()
      Form {
        TextField(tr("Tên phim", "Film stock"), text: $label.stockText)
        Picker(tr("Khổ ảnh", "Frame format"), selection: $label.format) {
          Text(tr("Chưa xác định", "Unknown")).tag(EdgeFormat?.none)
          ForEach(EdgeFormat.allCases, id: \.self) { format in
            Text(format.title).tag(Optional(format))
          }
        }
        TextField(tr("Mã DX", "DX code"), text: $barcode, prompt: Text("79-2"))
        TextField(tr("Số đầu dải", "First frame"), text: $first, prompt: Text("0, 0A, 1, 1A…"))
        Toggle(
          tr("Đảo chiều dải phim", "Reverse strip"),
          isOn: Binding(
            get: { label.reversed == true }, set: { label.reversed = $0 ? true : nil }))
        Toggle(tr("Đánh số giảm dần", "Descending numbers"), isOn: $label.descending)
      }
      .textFieldStyle(.roundedBorder)
      footer
    }
    .padding(24).frame(width: 540)
    .onAppear { load(studio.filmLabel) }
    .onChange(of: studio.filmLabel) { previous, next in
      if result == previous { load(next) }
    }
  }

  @ViewBuilder private var details: some View {
    if studio.readingEdges {
      ProgressView(tr("Đang đọc hai mép phim…", "Reading both film edges…")).controlSize(.small)
    } else if let error = studio.edgeError {
      Text(error).foregroundStyle(.secondary)
    } else if let reading = studio.edgeReading {
      evidence(reading)
    } else {
      Text(
        tr(
          "Cần ảnh quét có lỗ kéo phim và mép phim rõ ở cả hai bên. Bạn có thể nhập nhãn bên dưới.",
          "Both edges and their perforations must be visible. You can also enter a label below.")
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func evidence(_ reading: EdgeReading) -> some View {
    let proposed = reading.suggestion(for: studio.frames, current: result ?? studio.filmLabel)
    let usableNumber = reading.firstTick != nil && reading.stripDirection(studio.frames) != nil
    let confidence = Int((reading.stockConfidence * 100).rounded())
    let detected = usableNumber || reading.stock != nil || reading.dxCode != nil
    return VStack(alignment: .leading, spacing: 8) {
      if let image = reading.sample {
        Image(decorative: image, scale: 1).resizable().scaledToFit()
          .frame(maxWidth: .infinity, maxHeight: 64).background(.white).clipShape(
            .rect(cornerRadius: 4))
      }
      if let stock = reading.stock {
        Text("\(stock) · OCR \(confidence)%").font(.headline)
      } else {
        Text(
          reading.visionFailed
            ? tr("Không thể chạy OCR trên máy.", "On-device OCR could not run.")
            : tr("Không đọc được tên phim.", "Film stock unreadable."))
      }
      if let code = reading.dxCode {
        Text(
          tr(
            "DX \(code) · \(reading.codeCount) mã hợp lệ",
            "DX \(code) · \(reading.codeCount) valid codes"))
      }
      if usableNumber {
        Text(
          tr(
            "Số đầu dải \(proposed.first)\(proposed.suffix(at: 0)) · \(reading.numberMatches) khung khớp",
            "First frame \(proposed.first)\(proposed.suffix(at: 0)) · \(reading.numberMatches) matching frames"
          ))
      } else {
        Text(tr("Chưa xác định được số đầu dải.", "First frame unknown."))
      }
      HStack {
        Text(reading.format?.title ?? tr("Chưa rõ khổ ảnh", "Unknown format"))
          .foregroundStyle(.secondary)
        Spacer()
        Button(tr("Điền theo kết quả", "Use Reading")) { load(proposed) }
          .disabled(!detected && reading.format == nil)
      }
    }
    .monospacedDigit()
  }

  private var footer: some View {
    HStack {
      if result == nil {
        Text(
          tr(
            "Nhập số 0–99, có thể thêm A. Mã DX có dạng 79-2.",
            "Use 0–99 with optional A. DX example: 79-2.")
        )
        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      Button(tr("Hủy", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
      Button(tr("Áp dụng nhãn", "Apply Label")) {
        if let result {
          studio.filmLabel = result
          dismiss()
        }
      }.keyboardShortcut(.defaultAction).disabled(result == nil || studio.readingEdges)
    }
  }
}
