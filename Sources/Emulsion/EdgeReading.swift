import CoreGraphics
import Foundation

struct EdgeReading: Sendable {
  let stock: String?
  let stockMatches: Int
  let stockConfidence: Float
  let dxCode: String?
  let codeCount: Int
  let format: EdgeFormat?
  let firstTick: Int?
  let numberMatches: Int
  let visionFailed: Bool
  let sample: CGImage?
  private let original: [CGRect]
  private let reversed: Bool

  init(
    frames: [Frame], band: EdgeBand, marks: [EdgeMark], hits: [EdgeReader.TextHit],
    visionFailed: Bool
  ) throws {
    self.visionFailed = visionFailed
    original = frames.map(\.rect)
    let ratios = frames.map {
      band.horizontal ? $0.rect.width / $0.rect.height : $0.rect.height / $0.rect.width
    }.sorted()
    let kind = EdgeFormat.infer(ratio: ratios[ratios.count / 2])
    format = kind
    let stockHits = Self.stockHits(hits, single: frames.count == 1)
    stock = stockHits.first?.text
    stockMatches = Set(stockHits.map(\.frame)).count
    stockConfidence = stockHits.map(\.confidence).min() ?? 0
    let codes = Set(marks.map { $0.code.dxCode })
    let agreement = codes.count == 1 && Set(marks.map(\.reversed)).count == 1
    dxCode = agreement ? codes.first : nil
    codeCount = agreement ? marks.count : 0
    let backward = (agreement ? marks.first?.reversed : nil) ?? stockHits.first?.reversed ?? false
    reversed = backward
    sample = try stockHits.first?.image ?? band.crop(frames[0].rect, reversed: backward)
    let numbers = Self.numbering(
      frames: frames, band: band, marks: agreement ? marks : [], hits: hits,
      orientation: (backward, kind))
    firstTick = numbers.tick
    numberMatches = numbers.votes
  }

  private static func stockHits(
    _ hits: [EdgeReader.TextHit], single: Bool
  ) -> [EdgeReader.TextHit] {
    let names = hits.filter { hit in
      hit.text.filter(\.isLetter).count >= 3
        && hit.text.allSatisfy { $0.isLetter || $0.isNumber || " -+/.".contains($0) }
    }
    let sorted = Dictionary(grouping: names, by: \.text).values.sorted { left, right in
      if left.count != right.count { return left.count > right.count }
      let a = left[0].text.filter(\.isLetter).count
      let b = right[0].text.filter(\.isLetter).count
      if a != b { return a > b }
      let confidenceA = left.map(\.confidence).max() ?? 0
      let confidenceB = right.map(\.confidence).max() ?? 0
      if confidenceA != confidenceB { return confidenceA > confidenceB }
      return left[0].text < right[0].text
    }
    guard let winner = sorted.first,
      single || sorted.count == 1 || winner.count > sorted[1].count
    else { return [] }
    return winner
  }

  private static func numbering(
    frames: [Frame], band: EdgeBand, marks: [EdgeMark], hits: [EdgeReader.TextHit],
    orientation: (Bool, EdgeFormat?)
  ) -> (tick: Int?, votes: Int) {
    let (reversed, kind) = orientation
    guard let kind, kind != .panoramic else { return (nil, 0) }
    // A readable DX symbol takes precedence over isolated OCR digits. The
    // number precedes the barcode, near the trailing edge of the exposure.
    var votes = [Int: Set<Int>]()
    let numbered = marks.contains { $0.code.tick != nil }
    for (i, frame) in frames.enumerated() {
      let rect = frame.rect
      let distance = reversed ? frames.count - i - 1 : i
      let offset = distance * (kind == .half ? 1 : 2)
      let ticks: [Int]
      if numbered {
        let start = band.horizontal ? rect.minX : rect.minY
        let stop = band.horizontal ? rect.maxX : rect.maxY
        let end = reversed ? start : stop
        let tolerance = (band.horizontal ? rect.height : rect.width) * 0.35
        ticks = marks.filter {
          abs(CGFloat($0.position * band.step) - end) <= tolerance
        }.compactMap { $0.code.tick }
      } else {
        ticks = hits.filter { $0.frame == i && $0.reversed == reversed }
          .compactMap { EdgeReader.tick($0.text) }
      }
      for tick in ticks where tick >= offset && tick < 124 {
        votes[tick - offset, default: []].insert(i)
      }
    }
    guard let winner = votes.max(by: { $0.value.count < $1.value.count }),
      votes.values.filter({ $0.count == winner.value.count }).count == 1,
      numbered || winner.value.count > 1
    else { return (nil, 0) }
    return (winner.key, winner.value.count)
  }

  func stripDirection(_ frames: [Frame]) -> Bool? {
    guard frames.count == original.count else { return nil }
    let centers = frames.map { CGPoint(x: $0.rect.midX, y: $0.rect.midY) }
    if zip(original, centers).allSatisfy({ $0.contains($1) }) { return reversed }
    if zip(original.reversed(), centers).allSatisfy({ $0.contains($1) }) { return !reversed }
    return nil
  }

  func suggestion(for frames: [Frame], current: FilmLabel) -> FilmLabel {
    var label = current
    if let stock { label.stockText = stock }
    if let dxCode { label.dxCode = dxCode }
    if let format { label.format = format }
    if let firstTick, let reverse = stripDirection(frames) {
      label.first = firstTick / 2
      label.firstA = firstTick.isMultiple(of: 2) ? nil : true
      label.descending = false
      label.reversed = reverse ? true : nil
    }
    return label
  }

  func automaticLabel(for frames: [Frame]) -> FilmLabel? {
    guard stockMatches >= 2, stockConfidence >= 0.8, codeCount >= 2,
      numberMatches >= 2, numberMatches * 2 > frames.count, stripDirection(frames) != nil
    else { return nil }
    let label = suggestion(for: frames, current: FilmLabel())
    return label.isValid ? label : nil
  }
}
