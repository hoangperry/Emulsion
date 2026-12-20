import CoreGraphics
import CoreText
import Foundation

// Distances are in units of one perforation pitch. Keep the shape of the
// carrier independent of any small crop the photographer made to an exposure.
private struct FilmGauge {
  static let millimeters: CGFloat = 4.75
  static let height = 35 / millimeters
  let span: CGFloat
  let gap: CGFloat
  let rail: CGFloat

  init(aspect: CGFloat, format: EdgeFormat?) {
    let kind = format ?? EdgeFormat.infer(ratio: aspect) ?? (aspect < 1 ? .half : .full)
    // Full-frame scans show a 36.7 × 24.5 mm opening on a 38 mm advance.
    switch kind {
    case .half: self.init(pitches: 4, gap: 1, opening: 24)
    case .full: self.init(pitches: 8, gap: 1.3, opening: 24.5)
    case .panoramic:
      let count = ((aspect * 24 + 2) / Self.millimeters).rounded()
      self.init(pitches: min(18, max(8, count)), gap: 2, opening: 24)
    }
  }

  private init(pitches: CGFloat, gap: CGFloat, opening: CGFloat) {
    span = pitches
    self.gap = gap / Self.millimeters
    rail = (Self.height - opening / Self.millimeters) / 2
  }
}

extension ContactSheetLayout {
  func filmCell(at position: Int) -> CGRect {
    let slot = slots[position]
    guard pitch > 0 else { return slot }
    let width = (slot.width / pitch).rounded() * pitch
    let height = pitch * FilmGauge.height
    return slot.insetBy(dx: (slot.width - width) / 2, dy: (slot.height - height) / 2)
  }

  init(film aspects: [CGFloat], fullRoll: Bool = false, format: EdgeFormat? = nil) {
    let rows = fullRoll ? 7 : Int(sqrt(CGFloat(aspects.count)).rounded())
    let usable = Self.width - Self.margin * 2
    let gauges = aspects.map { FilmGauge(aspect: $0, format: format) }
    let widths = gauges.map(\.span)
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
    let step = min(usable / widest, allowed / FilmGauge.height)
    var bands: [CGRect] = []
    var cells: [CGRect] = []
    var y = top
    for row in runs {
      let width = step * widths[row].reduce(0, +)
      var x = ((Self.width - width) / 2).rounded()
      let band = CGRect(x: x, y: y, width: width, height: step * FilmGauge.height)
      bands.append(band)
      for gauge in gauges[row] {
        let cell = CGRect(x: x, y: y, width: step * gauge.span, height: band.height)
        cells.append(cell.insetBy(dx: step * gauge.gap / 2, dy: step * gauge.rail))
        x += cell.width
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

  private func filmPath(_ band: CGRect, pitch: CGFloat, originals: [CGRect]) -> CGPath {
    let path = CGMutablePath()
    path.addRect(band)
    let count = Int((band.width / pitch).rounded())
    // KS-1870 on a horizontal strip. The long dimension runs across the film.
    let millimeter = pitch / FilmGauge.millimeters
    let width = 1.98 * millimeter
    let height = 2.79 * millimeter
    let radius = 0.51 * millimeter
    let inset = 2.01 * millimeter + height / 2
    for i in 0..<count {
      let x = band.minX + (CGFloat(i) + 0.5) * pitch
      if originals.contains(where: { $0.contains(CGPoint(x: x, y: band.midY)) }) { continue }
      for y in [band.minY + inset, band.maxY - inset] {
        let hole = CGRect(
          x: x - width / 2, y: y - height / 2, width: width, height: height)
        path.addRoundedRect(in: hole, cornerWidth: radius, cornerHeight: radius)
      }
    }
    return path
  }

  func punch(_ band: CGRect, pitch: CGFloat, base: FilmBase?, originals: [CGRect]) {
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
    context.addPath(filmPath(band, pitch: pitch, originals: originals))
    context.fillPath(using: .evenOdd)
    context.restoreGState()
  }

  func edgeMark(
    _ tile: ContactSheet.Tile, previous: Int?, cell: CGRect, label: FilmLabel,
    base: FilmBase?
  ) throws {
    // A small separate exposure softens the lettering independently of the image.
    let pitch = cell.height / FilmGauge.height
    let step = min(72, ceil(pitch))
    let width = Int((cell.width / pitch).rounded() * step)
    let height = Int(ceil(FilmGauge.height * step))
    guard let space = context.colorSpace,
      let layer = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    let dark = CGColor(srgbRed: 0.16, green: 0.066, blue: 0.085, alpha: 1)
    let light = CGColor(srgbRed: 1, green: 0.75, blue: 0.44, alpha: 1)
    let ink = negative && (base?.green ?? 36500) > 16000 ? dark : light
    let letteringOpacity: CGFloat = negative ? 0.68 : 0.76
    layer.setFillColor(ink)
    // Keep the positive DX track and arrows at 64% after compositing.
    if !negative { layer.setAlpha(0.64 / letteringOpacity) }
    let edge = EdgeImprint(context: layer, pitch: step, ink: ink, descending: label.descending)
    edge.draw(tile, previous: previous, label: label)
    guard let codes = layer.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    context.saveGState()
    context.interpolationQuality = .medium
    context.setAlpha(letteringOpacity)
    let area = CGRect(
      x: cell.minX, y: CGFloat(context.height) - cell.maxY, width: cell.width, height: cell.height)
    // The clock track extends slightly beyond the outer ends of the holes.
    context.addPath(filmPath(area, pitch: pitch, originals: []))
    context.clip(using: .evenOdd)
    context.draw(codes, in: area)
    context.restoreGState()
  }
}

private struct EdgeImprint {
  let context: CGContext
  let pitch: CGFloat
  let ink: CGColor
  let descending: Bool
  private var span: CGFloat { CGFloat(context.width) / pitch }
  private var height: CGFloat { CGFloat(context.height) / pitch }

  // Reverse the advance and the two tracks together, keeping text legible.
  private func x(_ position: CGFloat) -> CGFloat {
    (descending ? span - position : position) * pitch
  }

  func draw(_ tile: ContactSheet.Tile, previous: Int?, label: FilmLabel) {
    let i = tile.number - 1
    let frame = label.number(at: i)
    let suffix = label.suffix(at: i)
    let marks = (tile.partial ? "*" : "") + (tile.simulated ? "†" : "")
    let main = frame >= 0 ? String(frame) + suffix : ""
    let stock = label.stock.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    let inset: CGFloat = span >= 8 ? 0.89 : 0.17
    let room = span - inset - 1.23
    stamp(
      stock.isEmpty ? "35 MM" : stock, at: inset, baseline: height - 0.31,
      size: 0.34, width: room, stock: true)
    stamp(main + marks, at: span - 0.57, baseline: height - 0.31, size: 0.34, width: 1.1)
    guard frame >= 0 else { return }

    func halfStep(_ number: Int) -> Int {
      label.number(at: number - 1) * 2 + (label.suffix(at: number - 1) == "A" ? 1 : 0)
    }
    let tick = halfStep(tile.number)
    let steps = span == 8 && label.format != .half ? 2 : 1
    for index in 0..<steps {
      let position = span - CGFloat(index) * 4
      let value = tick - index
      guard value >= 0 else { continue }
      lowerNumber(tick: value, at: position - 0.8)
      barcode(label: label, tick: value, cut: position)
    }
    // On physical film a symbol starts immediately after its number and
    // continues across the cut. A splice may join nonconsecutive numbers.
    barcode(label: label, tick: previous.map(halfStep) ?? (tick - steps), cut: 0)
  }

  private func lowerNumber(tick: Int, at position: CGFloat) {
    if tick.isMultiple(of: 2) {
      stamp(String(tick / 2), at: position, baseline: 0.065, size: 0.39, width: 0.69)
      return
    }
    stamp("\(tick / 2)A", at: position, baseline: 0.19, size: 0.28, width: 0.69)
    let points: [(CGFloat, CGFloat)] = [
      (-0.42, 0.04), (0.07, 0.04), (0.07, 0.01), (0.38, 0.062),
      (0.07, 0.114), (0.07, 0.084), (-0.42, 0.084),
    ]
    context.addLines(between: points.map { CGPoint(x: x(position - 0.15 + $0), y: $1 * pitch) })
    context.closePath()
    context.fillPath()
  }

  private func stamp(
    _ text: String, at position: CGFloat, baseline: CGFloat, size: CGFloat, width: CGFloat,
    stock: Bool = false
  ) {
    guard !text.isEmpty else { return }
    let font = NSAttributedString.Key(kCTFontAttributeName as String)
    let bold = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size * pitch, nil)
    let kern = NSAttributedString.Key(kCTKernAttributeName as String)
    let title = NSMutableAttributedString(
      string: text,
      attributes: [
        font: bold, NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
        kern: stock ? 0.019 * pitch : 0,
      ])
    if stock, let space = text.firstIndex(of: " ") {
      let medium = CTFontCreateWithName("HelveticaNeue-Medium" as CFString, size * pitch, nil)
      title.addAttribute(font, value: medium, range: NSRange(space..., in: text))
      title.addAttribute(kern, value: 0.037 * pitch, range: NSRange(..<space, in: text))
      title.addAttribute(kern, value: 0.13 * pitch, range: NSRange(space...space, in: text))
    }
    let line = CTLineCreateWithAttributedString(title)
    let length = max(1, CTLineGetTypographicBounds(line, nil, nil, nil))
    let stretch = min(stock ? 1.06 : 1.38, width * pitch / length)
    let offset = stock ? (descending ? length * stretch : 0) : length * stretch / 2
    context.saveGState()
    context.setAlpha(1)
    context.textMatrix = CGAffineTransform(scaleX: stretch, y: 1)
    context.textPosition = CGPoint(x: x(position) - offset, y: baseline * pitch)
    CTLineDraw(line, context)
    context.restoreGState()
  }

  private func barcode(label: FilmLabel, tick: Int, cut: CGFloat) {
    guard let bits = EdgeCode.printBits(label: label, tick: tick) else { return }
    let start = cut - 0.4
    let module: CGFloat = 2.7 / CGFloat(bits.count)
    // Viewed from the film edge, the data track is outside the clock track.
    for index in bits.indices {
      let clock = index < 5 || index >= bits.count - 3 || index.isMultiple(of: 2)
      guard bits[index] || clock else { continue }
      let position = start + CGFloat(index) * module
      let left = x(descending ? position + module : position)
      let y: CGFloat = bits[index] ? 0 : 0.215
      let top: CGFloat = clock ? 0.48 : 0.215
      context.addRect(
        CGRect(x: left, y: pitch * y, width: pitch * module, height: pitch * (top - y)))
    }
    context.fillPath()
  }
}

extension EdgeCode {
  /// Inverse of EdgeCode.init(bits:). Reserve the last four frame values in
  /// the same way as EdgeReader, and never infer a product from a stock name.
  static func printBits(label: FilmLabel, tick: Int) -> [Bool]? {
    guard (0..<124).contains(tick), label.isValid, let code = label.dxCode else { return nil }
    let fields = code.split(separator: "-")
    guard fields.count == 2, let product = Int(fields[0]), let generation = Int(fields[1])
    else { return nil }
    func binary(_ value: Int, count: Int) -> [Bool] {
      (0..<count).reversed().map { value & (1 << $0) != 0 }
    }
    let start = [true, false, true, false, true, false]
    let end = [false, true, false, true]
    let stock = binary(product, count: 7) + [false] + binary(generation, count: 4)
    let data = stock + binary(tick, count: 7) + [false]
    let parity = !data.filter { $0 }.count.isMultiple(of: 2)
    return start + data + [parity] + end
  }
}
