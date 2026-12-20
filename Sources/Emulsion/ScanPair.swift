import SwiftUI

struct ScanPair: Identifiable, Sendable {
  let id: UUID
  let first: URL
  let second: URL
  let infrared: URL?
  let mode: PassMode
  let fullBorder: Bool

  static func alternate(_ brightness: Int) -> Int { brightness == 0 ? -1 : 0 }

  init(folder: URL, mode: PassMode, fullBorder: Bool = false, id: UUID = UUID()) {
    self.id = id
    self.mode = mode
    self.fullBorder = fullBorder
    let prefix = "GT-X900-" + id.uuidString
    first = folder.appendingPathComponent(prefix + "-A.tif")
    let channel = folder.appendingPathComponent(prefix + "-IR.tif")
    second = mode.mergesRGB ? folder.appendingPathComponent(prefix + "-B.tif") : channel
    infrared = mode == .combined ? channel : nil
  }

  struct Step: Sendable {
    let url: URL
    let brightness: Int
    let infrared: Bool
  }

  func steps(brightness: Int) -> [Step] {
    let original = Step(url: first, brightness: brightness, infrared: false)
    let alternate = Step(url: second, brightness: Self.alternate(brightness), infrared: false)
    let channel = Step(url: infrared ?? second, brightness: 0, infrared: true)
    switch mode {
    case .merge: return [original, alternate]
    case .infrared: return [original, channel]
    case .combined: return [original, alternate, channel]
    }
  }

  // Index zero checks the driver without starting an acquisition.
  @MainActor func run(
    brightness: Int, skipping: Int = 0, perform: (Step, Int, Int) async throws -> Void
  ) async throws {
    let plan = steps(brightness: brightness)
    let pending = plan.enumerated().dropFirst(skipping)
    if let channel = pending.map(\.element).first(where: \.infrared) {
      try Task.checkCancellation()
      try await perform(channel, 0, plan.count)
    }
    for (index, step) in pending {
      try Task.checkCancellation()
      try await perform(step, index + 1, plan.count)
    }
  }
}

extension Studio {
  private func passFolder(_ mode: PassMode) -> URL? {
    let picker = NSOpenPanel()
    picker.canChooseDirectories = true
    picker.canChooseFiles = false
    picker.canCreateDirectories = true
    picker.prompt = tr("Lưu các lượt quét", "Save Original Scans")
    picker.message = tr(
      "Giữ phim cố định. Hai lượt dùng độ sáng khác nhau, thời gian phơi sáng tùy driver.",
      "Keep film still. Both scans use different brightness settings. Exposure time depends on the driver."
    )
    if mode.usesInfrared {
      picker.message = tr(
        "Giữ phim cố định. Kiểm tra hỗ trợ IR trước khi quét. Tránh phim đen trắng chứa bạc.",
        "Keep film still. Infrared support is checked first. Avoid silver-based black and white film."
      )
      if mode == .combined {
        picker.message += tr(
          " Hai lượt RGB đổi độ sáng của driver. Lượt thứ ba quét IR.",
          " Two RGB passes use different driver brightness levels. The third captures IR.")
      }
    }
    return picker.runModal() == .OK ? picker.url : nil
  }

  func capturePair(mode: PassMode = .merge) {
    let mount = self.mount
    let rect = scanArea(for: region)
    guard job == nil, !mode.usesInfrared || mount != .glass,
      ScanArea.fits(rect, dpi: dpi, mount: mount), canStartScan(), let folder = passFolder(mode)
    else { return }
    let pair = ScanPair(folder: folder, mode: mode, fullBorder: scanFullBorder)
    do {
      try startScan(ScanResumePlan(studio: self, regions: [rect], pair: pair))
    } catch { self.error = error.localizedDescription }
  }
}
