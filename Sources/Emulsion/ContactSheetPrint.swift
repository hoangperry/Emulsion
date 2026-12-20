import CoreGraphics
import CoreText
import Foundation

extension ContactSheet {
  func render(title: String, label: FilmLabel = FilmLabel()) throws -> CGImage {
    let places = try positions(label)
    let layout = printLayout(format: label.format)
    let width = Int(ContactSheetLayout.width)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: width, height: layout.height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    let film = !layout.strips.isEmpty
    let page = ContactSheetPrint(context: context, negative: negative, film: film)
    if film {
      page.filmHeader(title: title, count: tiles.count, stock: label.stock)
      if !scannedEdges || fullRoll {
        let originals = scannedEdges ? places.map { layout.filmCell(at: $0) } : []
        for band in layout.strips {
          page.punch(band, pitch: layout.pitch, base: base, originals: originals)
        }
      }
    } else {
      page.header(title: title, count: tiles.count)
    }
    for (index, tile) in tiles.enumerated() {
      try Task.checkCancellation()
      let position = places[index]
      let box = layout.boxes[position]
      page.draw(tile, in: fullRoll ? rollBox(tile, at: position) : box)
      if scannedEdges { continue }
      if film {
        let adjacent = position + (label.descending ? 1 : -1)
        let previous = places.firstIndex(of: adjacent).flatMap { i in
          abs(layout.slots[adjacent].midY - layout.slots[position].midY) < 1 ? tiles[i].number : nil
        }
        try page.edgeMark(
          tile, previous: previous, cell: layout.filmCell(at: position),
          label: label, base: base)
      } else {
        page.caption(tile, slot: layout.slots[index])
      }
    }
    page.footer(
      partial: !scannedEdges && tiles.contains(where: \.partial),
      simulated: tiles.contains(where: \.simulated))
    guard let result = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return result
  }

  // A cached strip may be reprinted after its format was identified or corrected.
  private func printLayout(format: EdgeFormat?) -> ContactSheetLayout {
    guard let format, !fullRoll, !scannedEdges, !layout.strips.isEmpty else { return layout }
    return ContactSheetLayout(
      film: tiles.map { $0.dimensions.width / $0.dimensions.height }, format: format)
  }

  private func positions(_ label: FilmLabel) throws -> [Int] {
    guard label.isValid else { throw CocoaError(.fileReadCorruptFile) }
    if !fullRoll { return Array(tiles.indices) }
    return try filmNumbers(label).map { label.descending ? 40 - $0 : $0 - 1 }
  }

  func filmNumbers(_ label: FilmLabel) throws -> [Int] {
    guard label.format != .half else { throw RollNumberError() }
    return try tiles.map { tile in
      let number = label.number(at: tile.number - 1)
      guard (1...40).contains(number) else { throw RollNumberError() }
      return number
    }
  }

  func rollBox(_ tile: Tile, at position: Int) -> CGRect {
    let box = scannedEdges ? layout.filmCell(at: position) : layout.boxes[position]
    let ratio = tile.dimensions.width / tile.dimensions.height
    let w = min(box.width, box.height * ratio)
    let h = min(box.height, box.width / ratio)
    return CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h)
  }

  struct RollNumberError: LocalizedError {
    var errorDescription: String? {
      tr(
        "Chọn các khung có số từ 1 đến 40 hoặc dùng Vừa ảnh.",
        "Use frames 1–40. For half frames, choose Fit scans.")
    }
  }
}

struct ContactSheetPrint {
  let context: CGContext
  let negative: Bool
  let film: Bool
  private let left = ContactSheetLayout.margin
  private var right: CGFloat { ContactSheetLayout.width - left }
  private var height: CGFloat { CGFloat(context.height) }
  private let cream = CGColor(srgbRed: 0.967, green: 0.956, blue: 0.923, alpha: 1)
  private let charcoal = CGColor(srgbRed: 0.091, green: 0.091, blue: 0.095, alpha: 1)
  private var ink: CGColor { negative && !film ? cream : charcoal }
  private var accent: CGColor {
    negative
      ? CGColor(srgbRed: 1, green: 0.69, blue: 0.32, alpha: 1)
      : CGColor(srgbRed: 0.74, green: 0.25, blue: 0.087, alpha: 1)
  }

  func brand(top: CGFloat) {
    context.saveGState()
    context.translateBy(x: left, y: height - top)
    context.scaleBy(x: 1, y: -1)
    SlideMark.draw(in: context, size: 56, ink: ink)
    context.restoreGState()
    text("Emulsion", x: left + 74, y: top + 46, size: 51, font: "HelveticaNeue-Bold", tracking: -2)
  }

  func header(title: String, count: Int) {
    context.setFillColor(negative ? charcoal : cream)
    context.fill(CGRect(x: 0, y: 0, width: ContactSheetLayout.width, height: height))
    brand(top: 88)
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

  func draw(_ tile: ContactSheet.Tile, in box: CGRect) {
    context.interpolationQuality = .high
    context.draw(
      tile.image,
      in: CGRect(x: box.minX, y: height - box.maxY, width: box.width, height: box.height))
  }

  func caption(_ tile: ContactSheet.Tile, slot: CGRect) {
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

  func text(
    _ string: String, x: CGFloat, y: CGFloat, size: CGFloat, font: String = "Menlo-Bold",
    width: CGFloat? = nil, tracking: CGFloat = 0, alignRight: Bool = false, color: CGColor? = nil
  ) {
    let attributes: [NSAttributedString.Key: Any] = [
      NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(
        font as CFString, size, nil),
      NSAttributedString.Key(kCTForegroundColorAttributeName as String): color ?? ink,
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
