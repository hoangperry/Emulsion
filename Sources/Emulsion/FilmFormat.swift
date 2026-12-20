import SwiftUI

/// Physical units are millimetres. Roll apertures are nominal guides, not hard crop boundaries.
enum FilmFormat: String, Codable, CaseIterable, Sendable {
  case standard, panorama
  case sixSix, sixSeven, sixEight, sixNine, sixTwelve, sixSeventeen
  case fourFive, eightTen

  var title: String {
    switch self {
    case .standard: tr("35 mm · Tự động", "35 mm · Auto")
    case .panorama: "35 mm · 65:24"
    case .sixSix: "120 · 6×6"
    case .sixSeven: "120 · 6×7"
    case .sixEight: "120 · 6×8"
    case .sixNine: "120 · 6×9"
    case .sixTwelve: "120 · 6×12"
    case .sixSeventeen: "120 · 6×17"
    case .fourFive: tr("Phim tấm · 4×5″", "Sheet film · 4×5″")
    case .eightTen: tr("Phim tấm · 8×10″", "Sheet film · 8×10″")
    }
  }

  var isSheet: Bool { self == .fourFive || self == .eightTen }
  var is35mm: Bool { self == .standard || self == .panorama }
  var isMedium: Bool { !is35mm && !isSheet }

  var sheetSize: CGSize? {
    switch self {
    case .fourFive: CGSize(width: 101.6, height: 127)
    case .eightTen: CGSize(width: 203.2, height: 254)
    default: nil
    }
  }

  var aperture: CGSize {
    if let size = sheetSize { return CGSize(width: size.height, height: size.width) }
    let length: Double =
      switch self {
      case .standard: 36
      case .panorama: 65
      case .sixSix: 56
      case .sixSeven: 69
      case .sixEight: 76
      case .sixNine: 84
      case .sixTwelve: 112
      case .sixSeventeen: 168
      case .fourFive, .eightTen: 0
      }
    return CGSize(width: length, height: is35mm ? 24 : 56)
  }

  var filmWidth: Double { sheetSize.map { Double($0.width) } ?? (is35mm ? 35 : 61.5) }
  var pitch: Double { aperture.width + (isSheet ? 0 : is35mm ? 2 : 4) }

  func supports(_ mount: ScanMount) -> Bool { self != .eightTen || mount == .glass }

  func areaKey(_ mount: ScanMount) -> String {
    self == .standard ? mount.areaKey : mount.areaKey + "." + rawValue
  }

  func frameArea(near center: CGPoint, mount: ScanMount, landscape: Bool) -> CGRect? {
    guard supports(mount), center.x.isFinite, center.y.isFinite else { return nil }
    let bed = mount.bedSize
    let long = aperture.width
    let short = aperture.height
    let horizontal = (landscape && long <= bed.width) || long > bed.height
    let size = CGSize(width: horizontal ? long : short, height: horizontal ? short : long)
    guard bed.width >= size.width, bed.height >= size.height else { return nil }
    let point = CGPoint(
      x: min(max(0, center.x - size.width / 2), bed.width - size.width),
      y: min(max(0, center.y - size.height / 2), bed.height - size.height))
    return CGRect(origin: point, size: size)
  }

  static let resolutions = [600, 1200, 2400, 3200]

  static func fittingDPI(_ area: CGRect, pixelLimit: Int = RasterIO.pixelLimit) -> Int? {
    guard pixelLimit > 1_000_000, !area.isEmpty else { return nil }
    return resolutions.last { resolution in
      let count = area.width * area.height * pow(Double(resolution) / 25.4, 2)
      return count >= 1000 && count <= Double(pixelLimit - 1_000_000)
    }
  }

  func suggestedDPI(for mount: ScanMount) -> Int {
    let preferred = is35mm && mount == .glass ? 1200 : 2400
    return min(preferred, Self.fittingDPI(CGRect(origin: .zero, size: aperture)) ?? 600)
  }
}

@Observable @MainActor final class FormatChoice {
  var value: FilmFormat
  init(_ value: FilmFormat) { self.value = value }
}

struct FilmFormatPicker: View {
  @Binding var selection: FilmFormat
  var body: some View {
    Picker(tr("Khổ phim", "Film Format"), selection: $selection) {
      ForEach(FilmFormat.allCases, id: \.self) { format in
        Text(format.title).tag(format)
      }
    }
  }
}

struct ImportFormatPicker: View {
  @Bindable var choice: FormatChoice
  var body: some View {
    FilmFormatPicker(selection: $choice.value).frame(width: 295).padding(10)
  }
}

extension Studio {
  var candidates: [CGRect] {
    get { pinnedAreas.isEmpty ? detectedAreas : pinnedAreas }
    set {
      detectedAreas = newValue
      pinnedAreas = []
    }
  }

  var canPinArea: Bool {
    guard previewRaster != nil, filmFormat != .standard, filmFormat != .eightTen,
      mount.contains(region), pinnedAreas.count < 64,
      ScanArea.fits(scanArea(for: region), dpi: dpi, mount: mount)
    else { return false }
    return !pinnedAreas.contains { pinned in
      let overlap = region.intersection(pinned)
      let smaller = min(region.width * region.height, pinned.width * pinned.height)
      return !overlap.isEmpty && overlap.width * overlap.height > smaller * 0.10
    }
  }

  var invalidPinIndex: Int? {
    pinnedAreas.firstIndex { !ScanArea.fits(scanArea(for: $0), dpi: dpi, mount: mount) }
  }

  var fittingPinDPI: Int? {
    FilmFormat.resolutions.last { resolution in
      resolution < dpi
        && pinnedAreas.allSatisfy {
          ScanArea.fits(scanArea(for: $0), dpi: resolution, mount: mount)
        }
    }
  }

  func pinArea() {
    guard canPinArea else { return }
    pinnedAreas.append(region)
  }

  func resetForFormat(defaults: UserDefaults = .standard) {
    if !filmFormat.supports(mount) { mount = .glass }
    if !filmFormat.is35mm { scanFullBorder = false }
    remembered = ScanArea.decode(
      defaults.array(forKey: filmFormat.areaKey(mount)) as? [Double] ?? [], mount: mount)
    dpi = filmFormat.suggestedDPI(for: mount)
    candidates =
      previewRaster.map {
        BedDetector.regions(in: $0, dpi: boardDPI, mount: mount, format: filmFormat)
      } ?? []
    region =
      filmFormat == .eightTen
      ? CGRect(origin: .zero, size: mount.bedSize) : candidates.first ?? .zero
  }

  var frameGuideSize: CGSize {
    filmFormat.frameArea(
      near: .zero, mount: mount, landscape: region.width > region.height
    )?.size ?? filmFormat.aperture
  }

  func placeFrame(landscape: Bool) {
    let center =
      region.isEmpty
      ? CGPoint(x: mount.bedSize.width / 2, y: mount.bedSize.height / 2)
      : CGPoint(x: region.midX, y: region.midY)
    if let frame = filmFormat.frameArea(near: center, mount: mount, landscape: landscape) {
      region = frame
    }
  }
}
