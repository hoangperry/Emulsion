import SwiftUI

struct ScannerPassAdvice: Sendable {
  let samples: Int
  let clipped: Int
  let spots: Int
  let monochrome: Bool

  private var suggestsRGB: Bool { clipped * 100 >= samples }
  private var suggestsIR: Bool { spots >= 3 && !monochrome }

  func mode(for mount: ScanMount) -> PassMode? {
    if suggestsIR && mount != .glass { return suggestsRGB ? .combined : .infrared }
    return suggestsRGB ? .merge : nil
  }

  static func measure(_ strip: Strip, frame: Frame, edit: Adjust, quality: QualityCheck)
    throws -> Self?
  {
    let image = strip.image
    guard !frame.partial, image.hasValidDimensions, let preview = quality.image else { return nil }
    let area = FilmBorder(strip, frame: frame, edit: edit).sample
    guard !area.isEmpty, min(area.width, area.height) >= 48 else { return nil }

    // Use the same central two thirds on both axes, even on an unverified crop.
    // This margin is invariant to the preview's rotation, mirror and reduction.
    let center = area.insetBy(dx: area.width / 6, dy: area.height / 6)
    let view = CGRect(x: 0, y: 0, width: preview.width, height: preview.height)
    let interior = view.insetBy(dx: view.width / 6, dy: view.height / 6)
    let spots = quality.summary.spots.filter { interior.contains($0) }.count
    let step = max(1, Int(sqrt(center.width * center.height / 100_000)))
    var samples = 0
    var clipped = 0
    var color = 0
    // Rendered endpoints can come from Levels or negative conversion. Measure
    // the source instead, counting each sampled pixel at most once.
    for y in stride(from: Int(ceil(center.minY)), to: Int(center.maxY), by: step) {
      try Task.checkCancellation()
      for x in stride(from: Int(ceil(center.minX)), to: Int(center.maxX), by: step) {
        let i = (y * image.width + x) * 3
        let r = image.pixels[i]
        let g = image.pixels[i + 1]
        let b = image.pixels[i + 2]
        let low = min(r, g, b)
        let high = max(r, g, b)
        if low == 0 || high == .max { clipped += 1 }
        if high - low > 1250 { color += 1 }
        samples += 1
      }
    }
    return Self(
      samples: samples, clipped: clipped, spots: spots,
      monochrome: edit.monochrome || color * 100 < samples)
  }

  func headline(_ mount: ScanMount) -> String {
    switch mode(for: mount) {
    case .merge: tr("Thử hai độ sáng RGB", "Try two RGB brightness levels")
    case .infrared: tr("Cân nhắc RGB + IR", "Consider RGB + IR")
    case .combined: tr("Cân nhắc 2 RGB + IR", "Consider 2 RGB + IR")
    case nil: tr("Giữ một lượt RGB", "Stay with one RGB pass")
    }
  }

  func reason(_ mount: ScanMount) -> String {
    let percent = String(format: "%.1f%%", Double(clipped) * 100 / Double(samples))
    let summary = tr(
      "Giữa khung · \(percent) mẫu chạm ngưỡng RGB gốc, \(spots) đốm nghi bụi.",
      "Frame center · \(percent) of source samples clip in RGB, \(spots) possible dust spots.")
    var lines = [summary]
    if suggestsRGB {
      lines.append(
        tr(
          "Thử hai mức sáng TIFF trên cùng vùng phim. Có thể vẫn mất chi tiết.",
          "Try two TIFF brightness levels on the same area. Detail may still be lost."))
    }
    if spots >= 3 {
      if monochrome {
        lines.append(
          tr(
            "Ảnh đơn sắc hoặc gần đơn sắc. Tránh IR với phim đen trắng chứa bạc.",
            "Monochrome or nearly neutral. Avoid IR on silver-based B&W film."))
      } else if mount == .glass {
        lines.append(
          tr(
            "IR cần khay hoặc ANR nâng. Tránh phim đen trắng chứa bạc.",
            "IR requires a holder or raised ANR. Avoid silver-based B&W film."))
      } else {
        lines.append(
          tr(
            "Xem bụi ở 1:1. Chỉ thử IR nếu phim cho tia hồng ngoại đi qua. Tránh phim đen trắng chứa bạc.",
            "Check spots at 1:1. Try IR only on IR-transparent film. Avoid silver-based B&W film."))
      }
    }
    return lines.joined(separator: " ")
  }
}

struct ScannerPassReadout: View {
  let advice: ScannerPassAdvice
  let mount: ScanMount

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text(tr("Gợi ý quét lại", "Rescan suggestion")).font(.caption).foregroundStyle(.secondary)
      Text(advice.headline(mount)).fontWeight(.medium)
      Text(advice.reason(mount)).font(.caption).foregroundStyle(.secondary)
    }
    .fixedSize(horizontal: false, vertical: true)
    .accessibilityElement(children: .combine)
  }
}
