import SwiftUI

struct ScanPair: Identifiable, Sendable {
  let id = UUID()
  let first: URL
  let second: URL
  let infrared: URL?
  let mode: PassMode
  let fullBorder: Bool

  static func alternate(_ brightness: Int) -> Int { brightness == 0 ? -1 : 0 }

  init(folder: URL, mode: PassMode, fullBorder: Bool = false) {
    self.mode = mode
    self.fullBorder = fullBorder
    let prefix = "GT-X900-" + UUID().uuidString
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
    brightness: Int, perform: (Step, Int, Int) async throws -> Void
  ) async throws {
    let plan = steps(brightness: brightness)
    if let channel = plan.first(where: \.infrared) {
      try Task.checkCancellation()
      try await perform(channel, 0, plan.count)
    }
    for (index, step) in plan.enumerated() {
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
    let dpi = self.dpi
    let focus = calibrationFocus
    let brightness = scanBrightness
    guard job == nil, !mode.usesInfrared || mount != .glass,
      ScanArea.fits(rect, dpi: dpi, mount: mount), let folder = passFolder(mode)
    else { return }
    let pair = ScanPair(folder: folder, mode: mode, fullBorder: scanFullBorder)
    error = nil
    elapsed = ""
    start(tr("Chuẩn bị quét", "Preparing scans")) {
      try await self.quitMonitorIfRequested()
      var completed = 0
      do {
        try await pair.run(brightness: brightness) { step, index, total in
          let kind = step.infrared ? "IR" : "RGB · \(step.brightness)"
          self.status =
            index == 0
            ? tr("Kiểm tra hỗ trợ IR", "Checking infrared support")
            : tr("Quét lượt", "Scanning pass") + " \(index)/\(total) · " + kind
          try await Scanner.capture(
            to: step.url, dpi: dpi, rect: rect, brightness: step.brightness, mount: mount,
            focus: focus, infrared: step.infrared, probe: index == 0)
          completed = index
        }
        self.scanPair = pair
      } catch {
        if completed > 0 {
          self.elapsed =
            tr("Đã lưu \(completed) TIFF", "Saved \(completed) TIFF") + " · "
            + folder.lastPathComponent
        }
        throw error
      }
    }
  }
}
