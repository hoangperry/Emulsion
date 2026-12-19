import CoreGraphics
import Foundation

extension ContactSheetLayout {
  func filmCell(at position: Int) -> CGRect {
    slots[position].insetBy(dx: -pitch * 0.22, dy: -pitch * 1.14)
  }

  init(film aspects: [CGFloat], fullRoll: Bool = false) {
    let rows = fullRoll ? 7 : Int(sqrt(CGFloat(aspects.count)).rounded())
    let usable = Self.width - Self.margin * 2
    // In perforation pitches a 35 mm frame is about 5.04 high and 8 across
    // including the space between exposures. Match the scale of the longest row.
    let widths = aspects.map { 5.04 * min(2.4, max(0.55, $0)) + 0.44 }
    var runs: [Range<Int>] = []
    var start = 0
    for remaining in (1...rows).reversed() {
      let count =
        fullRoll
        ? min(6, aspects.count - start) : (aspects.count - start + remaining - 1) / remaining
      runs.append(start..<(start + count))
      start += count
    }
    let widest = runs.map { widths[$0].reduce(0, +) }.max() ?? 1
    let top: CGFloat = 322
    let bottom: CGFloat = 220
    let gap: CGFloat = 78
    let allowed = (4800 - top - bottom + gap) / CGFloat(rows) - gap
    let step = min(usable / widest, allowed / 7.32)
    var bands: [CGRect] = []
    var cells: [CGRect] = []
    var y = top
    for row in runs {
      let width = step * widths[row].reduce(0, +)
      var x = ((Self.width - width) / 2).rounded()
      let band = CGRect(x: x, y: y, width: width, height: step * 7.32)
      bands.append(band)
      for span in widths[row] {
        cells.append(
          CGRect(
            x: x + step * 0.22, y: y + step * 1.14,
            width: step * (span - 0.44), height: step * 5.04))
        x += step * span
      }
      y = band.maxY + gap
    }
    pitch = step
    strips = bands
    slots = cells
    boxes = zip(cells, aspects).map { slot, ratio in
      let w = min(slot.width, slot.height * ratio)
      let h = min(slot.height, slot.width / ratio)
      return CGRect(x: slot.midX - w / 2, y: slot.midY - h / 2, width: w, height: h)
    }
    height = Int((y - gap + bottom).rounded())
  }
}

extension ContactSheetPrint {
  func filmHeader(title: String, count: Int, stock: String) {
    let left = ContactSheetLayout.margin
    let right = ContactSheetLayout.width - left
    let paper = CGColor(srgbRed: 0.947, green: 0.941, blue: 0.923, alpha: 1)
    context.setFillColor(paper)
    context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
    text("EMULSION", x: left, y: 100, size: 41, font: "AvenirNext-Bold", tracking: 10)
    let film = stock.trimmingCharacters(in: .whitespacesAndNewlines)
    if !film.isEmpty {
      text(" /  " + film.uppercased(), x: left + 330, y: 100, size: 41, width: 2400, tracking: 4)
    }
    let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
    text(
      name.isEmpty ? tr("Bảng ảnh", "Contact sheet") : name,
      x: left - 4, y: 239, size: 124, font: "Georgia", width: 2440)
    let polarity = negative ? tr("ÂM BẢN", "NEGATIVE") : tr("DƯƠNG BẢN", "POSITIVE")
    let unit = tr("KHUNG", count == 1 ? "FRAME" : "FRAMES")
    text(polarity, x: right, y: 166, size: 46, tracking: 4, alignRight: true)
    text(
      String(format: "%02d  ", count) + unit, x: right, y: 234, size: 43, font: "Menlo-Regular",
      tracking: 2, alignRight: true)
  }

  func punch(_ band: CGRect, pitch: CGFloat, base: FilmBase?, originals: [CGRect]) {
    let path = CGMutablePath()
    path.addRect(band)
    let count = Int((band.width / pitch).rounded())
    let spacing = band.width / CGFloat(count)
    let radius = spacing * 0.052
    for i in 0..<count {
      let x = band.minX + (CGFloat(i) + 0.295) * spacing
      if originals.contains(where: { $0.contains(CGPoint(x: x, y: band.midY)) }) { continue }
      for y in [band.minY + 0.68 * pitch, band.maxY - 0.68 * pitch] {
        let hole = CGRect(x: x, y: y - pitch * 0.26, width: spacing * 0.41, height: pitch * 0.52)
        path.addRoundedRect(in: hole, cornerWidth: radius, cornerHeight: radius)
      }
    }
    context.saveGState()
    context.translateBy(x: 0, y: CGFloat(context.height))
    context.scaleBy(x: 1, y: -1)
    if negative {
      let mask = base ?? FilmBase(red: 36500, green: 36500, blue: 36500)
      context.setFillColor(
        CGColor(
          srgbRed: CGFloat(mask.red) / 65535, green: CGFloat(mask.green) / 65535,
          blue: CGFloat(mask.blue) / 65535, alpha: 1))
    } else {
      context.setFillColor(CGColor(srgbRed: 0.047, green: 0.045, blue: 0.044, alpha: 1))
    }
    context.addPath(path)
    context.fillPath(using: .evenOdd)
    context.restoreGState()
  }

  func edgeMark(
    _ tile: ContactSheet.Tile, slot: CGRect, pitch: CGFloat, label: FilmLabel, base: FilmBase?
  ) throws {
    // Expose only the markings at lower resolution. Linear interpolation
    // softens the type without filtering a single pixel of the photograph.
    let band = slot.insetBy(dx: 0, dy: -pitch * 1.14)
    let reduction = max(1, pitch / 77)
    let width = Int(ceil(band.width / reduction))
    let height = Int(ceil(band.height / reduction))
    guard let space = context.colorSpace,
      let layer = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    let step = CGFloat(height) / 7.32
    let local = CGRect(x: 0, y: 1.14 * step, width: CGFloat(width), height: 5.04 * step)
    let rail = ContactSheetPrint(context: layer, negative: negative, film: true)
    rail.lettering(tile, slot: local, pitch: step, label: label, base: base)
    guard let codes = layer.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    context.saveGState()
    context.interpolationQuality = .medium
    context.setAlpha(negative ? 0.59 : 0.54)
    context.draw(
      codes,
      in: CGRect(
        x: band.minX, y: CGFloat(context.height) - band.maxY,
        width: band.width, height: band.height))
    context.restoreGState()
  }

  private func lettering(
    _ tile: ContactSheet.Tile, slot: CGRect, pitch: CGFloat, label: FilmLabel, base: FilmBase?
  ) {
    let light = CGColor(srgbRed: 0.99, green: 0.72, blue: 0.39, alpha: 1)
    let dark = CGColor(srgbRed: 0.13, green: 0.066, blue: 0.052, alpha: 1)
    let ink = negative && (base?.green ?? 36500) > 19660 ? dark : light
    let frame = label.number(at: tile.number - 1)
    let marks = (tile.partial ? "*" : "") + (tile.simulated ? "†" : "")
    let number = (frame >= 0 ? String(frame) + label.suffix(at: tile.number - 1) : "") + marks
    let size = min(pitch * 0.323, slot.width / 5)
    let top = slot.minY - pitch * 0.79
    let bottom = slot.maxY + pitch * 1.065
    let stock = label.stock.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    let room = slot.width - size * 3.55
    if room > size * 2 {
      let name = stock.isEmpty ? "35 MM" : stock
      let typeSize = min(size, max(size * 0.66, room / CGFloat(max(1, name.count)) / 0.68))
      text(
        name, x: slot.minX, y: top, size: typeSize, font: "HelveticaNeue-Medium", width: room,
        tracking: typeSize * 0.07,
        color: ink)
    }
    for baseline in [top, bottom] {
      text(
        number, x: slot.maxX, y: baseline, size: size, font: "HelveticaNeue-Medium",
        alignRight: true, color: ink)
    }
    if frame >= 0 && label.format != .half && label.firstA != true && slot.width > size * 7 {
      let half = label.descending ? frame : frame - 1
      if half >= 0 {
        text(
          "\(half)A", x: slot.midX - size, y: bottom, size: size * 0.79,
          font: "HelveticaNeue-Medium", color: ink)
      }
    }
    let x = slot.minX
    let y = CGFloat(context.height) - bottom
    context.setFillColor(ink)
    context.move(to: CGPoint(x: x, y: y))
    context.addLine(to: CGPoint(x: x, y: y + size * 0.68))
    context.addLine(to: CGPoint(x: x + size * 1.15, y: y + size * 0.34))
    context.fillPath()
  }
}
