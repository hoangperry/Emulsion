import Foundation

enum ScanMount: Sendable {
  case glass
  case anr
  case holder

  var source: String { self == .glass ? "TPU8x10" : "Transparency Unit" }
  var focus: Int { self == .glass ? 64 : 89 }
  var areaKey: String {
    switch self {
    case .glass: ScanArea.key
    case .anr: "ANR.TransparencyUnit.v1"
    case .holder: "V850.TransparencyUnit.v1"
    }
  }

  // The GT-X900 reports a 28,320 × 46,560 dot TPU at its 4,800 dpi base resolution.
  var bedSize: CGSize {
    switch self {
    case .glass: CGSize(width: 203.2, height: 254)
    case .anr, .holder: CGSize(width: 149.86, height: 246.38)
    }
  }

  func contains(_ rect: CGRect) -> Bool {
    let tolerance = self == .glass ? 0.01 : 0.000001
    return rect.origin.x >= 0 && rect.origin.y >= 0
      && rect.size.width >= 0.1 && rect.size.height >= 0.1
      && rect.maxX <= bedSize.width + tolerance && rect.maxY <= bedSize.height + tolerance
  }
}
