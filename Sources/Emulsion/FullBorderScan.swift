import Foundation

/// Physical scanner coordinates in millimetres. A 1.5 mm margin on each side
/// leaves room for 75 dpi preview rounding and slight positioning differences.
struct FullBorderScan: Sendable {
  let area: CGRect
  let truncated: Bool
  private static let breadth: CGFloat = 38

  static var holderHint: String {
    tr(
      "Khay V850 che hai hàng lỗ. Dùng kính ANR để quét cả viền.",
      "The V850 holder covers both rows of holes. Use ANR glass to scan the edges.")
  }

  static var clippedHint: String {
    tr(
      "Có thể thiếu mép phim. Căn lại dải phim rồi quét xem trước.",
      "Film edges may be cut off. Realign the strip and preview again.")
  }

  /// Manual rectangles may describe one photo or a whole, already padded strip.
  /// A 24 × 18 mm half-frame runs along its shorter dimension.
  init?(_ region: CGRect, mount: ScanMount, bed: CGRect? = nil) {
    guard mount != .holder, mount.contains(region) else { return nil }
    let bounds = CGRect(origin: .zero, size: mount.bedSize)
    let short = min(region.width, region.height)
    let long = max(region.width, region.height)
    let half = (15...20).contains(short) && (21...27).contains(long)
    let horizontal = (region.width > region.height) != half
    let rect = Self.alongStrip(region, horizontal)
    let breadth = max(Self.breadth, rect.height)
    let length = max(rect.width, min(half ? 20 : 38, rect.width + 2))
    let padded = rect.insetBy(dx: (rect.width - length) / 2, dy: (rect.height - breadth) / 2)
    self.init(
      requested: Self.alongStrip(padded, horizontal), bed: bed?.intersection(bounds) ?? bounds,
      partial: false)
  }

  /// Split inter-frame gaps in film coordinates. Adjacent bed rectangles may
  /// overlap after rotation because each pass must retain all four corners.
  init?(
    strip: Strip, index: Int, transform: CGAffineTransform, unit: CGFloat, bed: CGRect
  ) {
    guard strip.frames.indices.contains(index), unit.isFinite, unit > 0 else { return nil }
    let horizontal = strip.image.width > strip.image.height
    func aperture(_ i: Int) -> CGRect {
      Self.alongStrip(strip.frames[i].rect, horizontal)
    }
    let rect = aperture(index)
    let margin = 1.2 / unit
    let before = index == 0 ? margin : min(margin, max(0, rect.minX - aperture(index - 1).maxX) / 2)
    let after =
      index + 1 == strip.frames.count
      ? margin
      : min(margin, max(0, aperture(index + 1).minX - rect.maxX) / 2)
    let height = max(rect.height, Self.breadth / unit)
    let padded = CGRect(
      x: rect.minX - before, y: rect.midY - height / 2,
      width: rect.width + before + after, height: height)
    self.init(
      requested: Self.alongStrip(padded, horizontal).applying(transform), bed: bed,
      partial: strip.frames[index].partial)
  }

  private init?(requested: CGRect, bed: CGRect, partial: Bool) {
    let clipped = requested.intersection(bed)
    guard !clipped.isEmpty, clipped.width >= 0.1, clipped.height >= 0.1 else { return nil }
    area = clipped
    truncated =
      partial || clipped.minX <= bed.minX || clipped.maxX >= bed.maxX
      || clipped.minY <= bed.minY || clipped.maxY >= bed.maxY
  }

  private static func alongStrip(_ rect: CGRect, _ horizontal: Bool) -> CGRect {
    horizontal ? rect : CGRect(x: rect.minY, y: rect.minX, width: rect.height, height: rect.width)
  }
}
