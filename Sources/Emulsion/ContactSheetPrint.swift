import CoreGraphics
import CoreText
import Foundation

extension ContactSheet {
  func render(title: String) throws -> CGImage {
    let width = Int(ContactSheetLayout.width)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: layout.height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    let page = ContactSheetPrint(context: context, negative: negative)
    page.header(title: title, count: tiles.count)
    for (index, tile) in tiles.enumerated() {
      try Task.checkCancellation()
      page.draw(tile, in: layout.boxes[index], slot: layout.slots[index])
    }
    page.footer(
      partial: tiles.contains(where: \.partial), simulated: tiles.contains(where: \.simulated))
    guard let result = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return result
  }
}

private struct ContactSheetPrint {
  let context: CGContext
  let negative: Bool
  private let left = ContactSheetLayout.margin
  private var right: CGFloat { ContactSheetLayout.width - left }
  private var height: CGFloat { CGFloat(context.height) }
  private let cream = CGColor(srgbRed: 0.967, green: 0.956, blue: 0.923, alpha: 1)
  private let charcoal = CGColor(srgbRed: 0.091, green: 0.091, blue: 0.095, alpha: 1)
  private var ink: CGColor { negative ? cream : charcoal }
  private var accent: CGColor {
    negative
      ? CGColor(srgbRed: 1, green: 0.69, blue: 0.32, alpha: 1)
      : CGColor(srgbRed: 0.74, green: 0.25, blue: 0.087, alpha: 1)
  }

  func header(title: String, count: Int) {
    context.setFillColor(negative ? charcoal : cream)
    context.fill(CGRect(x: 0, y: 0, width: ContactSheetLayout.width, height: height))
    for i in 0..<3 {
      bar(left + CGFloat(i) * 31, 96, 21, 41, color: accent)
    }
    text("EMULSION", x: left + 119, y: 135, size: 50, font: "AvenirNext-Bold", tracking: 11)
    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
    text(
      name.isEmpty ? tr("Bảng ảnh", "Contact sheet") : name,
      x: left - 5, y: 292, size: 144, font: "Georgia", width: 2430)
    let polarity = negative ? tr("ÂM BẢN", "NEGATIVE") : tr("DƯƠNG BẢN", "POSITIVE")
    text(polarity, x: right - 146, y: 215, size: 51, tracking: 4, alignRight: true)
    let unit = tr("KHUNG", count == 1 ? "FRAME" : "FRAMES")
    text(String(format: "%02d  ", count) + unit, x: right - 146, y: 284, size: 43, alignRight: true)
    context.setFillColor(accent)
    context.fillEllipse(in: CGRect(x: right - 110, y: height - 284, width: 110, height: 110))
    let paper = negative ? charcoal : cream
    bar(right - 85, 224, 60, 10, color: paper)
    if !negative { bar(right - 60, 199, 10, 60, color: paper) }
    bar(left, 355, right - left, 3, color: ink)
  }

  func draw(_ tile: ContactSheet.Tile, in box: CGRect, slot: CGRect) {
    context.interpolationQuality = .high
    context.draw(
      tile.image,
      in: CGRect(x: box.minX, y: height - box.maxY, width: box.width, height: box.height))
    let y = slot.maxY + 60
    let number = String(format: "%02d", tile.number)
    let marks = (tile.partial ? "*" : "") + (tile.simulated ? "†" : "")
    let numberSize = min(49, (slot.width - 35) / 2.6)
    bar(slot.minX, y - numberSize * 0.76, 13, numberSize * 0.76, color: accent)
    text(number + marks, x: slot.minX + 32, y: y, size: numberSize)
    if slot.width > 530 {
      let size = tile.dimensions
      let label = "\(Int(size.width)) × \(Int(size.height))"
      text(label, x: slot.maxX, y: y, size: 35, font: "Menlo-Regular", alignRight: true)
    }
  }

  func footer(partial: Bool, simulated: Bool) {
    bar(left, height - 161, right - left, 3, color: ink)
    var labels = [tr("BẢNG ẢNH", "CONTACT SHEET")]
    if partial { labels.append(tr("* THIẾU MÉP", "* PARTIAL")) }
    if simulated { labels.append(tr("† ÂM BẢN MÔ PHỎNG", "† SIMULATED NEGATIVE")) }
    text(
      labels.joined(separator: "     /     "), x: left, y: height - 71, size: 40,
      font: "Menlo-Regular", tracking: 2)
    for i in 0..<10 {
      let step = CGFloat(negative ? 9 - i : i) / 9
      let color = CGColor(srgbRed: step, green: step, blue: step, alpha: 1)
      bar(right - CGFloat(10 - i) * 65, height - 114, 65, 45, color: color)
    }
  }

  private func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, color: CGColor) {
    context.setFillColor(color)
    context.fill(CGRect(x: x, y: height - y - h, width: w, height: h))
  }

  private func text(
    _ string: String, x: CGFloat, y: CGFloat, size: CGFloat, font: String = "Menlo-Bold",
    width: CGFloat? = nil, tracking: CGFloat = 0, alignRight: Bool = false
  ) {
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(
        font as CFString, size, nil),
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
      NSAttributedString.Key(kCTKernAttributeName as String): tracking,
    ]
    func line(_ value: String) -> CTLine {
      CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
    }
    let full = line(string)
    let fitted = width.flatMap { CTLineCreateTruncatedLine(full, $0, .end, line("…")) } ?? full
    let offset = alignRight ? CTLineGetTypographicBounds(fitted, nil, nil, nil) : 0
    context.saveGState()
    context.textMatrix = .identity
    context.textPosition = CGPoint(x: x - offset, y: height - y)
    CTLineDraw(fitted, context)
    context.restoreGState()
  }
}
