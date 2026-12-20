import SwiftUI

struct ScanPair: Identifiable, Sendable {
  let id = UUID()
  let first: URL
  let second: URL
  let mode: PassMode
  let fullBorder: Bool

  static func alternate(_ brightness: Int) -> Int { brightness == 0 ? -1 : 0 }

  init(folder: URL, mode: PassMode, fullBorder: Bool = false) {
    self.mode = mode
    self.fullBorder = fullBorder
    let prefix = "GT-X900-" + UUID().uuidString
    first = folder.appendingPathComponent(prefix + "-A.tif")
    second = folder.appendingPathComponent(prefix + (mode == .merge ? "-B.tif" : "-IR.tif"))
  }
}

extension Studio {
  func capturePair(mode: PassMode = .merge) {
    let mount = self.mount
    let rect = scanArea(for: region)
    let fullBorder = scanFullBorder
    let dpi = self.dpi
    let focus = calibrationFocus
    let brightness = scanBrightness
    guard job == nil, ScanArea.fits(rect, dpi: dpi, mount: mount) else { return }
    let picker = NSOpenPanel()
    picker.canChooseDirectories = true
    picker.canChooseFiles = false
    picker.canCreateDirectories = true
    picker.prompt = tr("Lưu hai bản quét", "Save Both Scans")
    picker.message = tr(
      "Giữ phim cố định. Hai lượt dùng độ sáng khác nhau, thời gian phơi sáng tùy driver.",
      "Keep film still. Both scans use different brightness settings. Exposure time depends on the driver."
    )
    if mode == .infrared {
      picker.message = tr(
        "Thử nghiệm. Kiểm tra hỗ trợ IR trước khi quét. Giữ phim cố định và kiểm tra kênh IR trước khi sửa.",
        "Experimental. Checks for Infrared before scanning. Keep film still and verify the IR channel before cleaning."
      )
    }
    guard picker.runModal() == .OK, let folder = picker.url else { return }
    let pair = ScanPair(folder: folder, mode: mode, fullBorder: fullBorder)
    error = nil
    start(tr("Đang quét hai lượt", "Scanning a pair")) {
      try await self.quitMonitorIfRequested()
      if mode == .infrared {
        try await Scanner.capture(
          to: pair.second, dpi: dpi, rect: rect, mount: mount, focus: focus,
          infrared: true, probe: true)
      }
      try Task.checkCancellation()
      try await Scanner.capture(
        to: pair.first, dpi: dpi, rect: rect, preview: false,
        brightness: brightness, mount: mount, focus: focus)
      self.status = tr("Quét lượt 2/2", "Scanning pass 2/2")
      do {
        try Task.checkCancellation()
        try await Scanner.capture(
          to: pair.second, dpi: dpi, rect: rect, preview: false,
          brightness: mode == .infrared ? 0 : ScanPair.alternate(brightness), mount: mount,
          focus: focus, infrared: mode == .infrared)
      } catch {
        self.elapsed =
          tr("Đã giữ lượt đầu", "Kept the first pass") + " · " + pair.first.lastPathComponent
        throw error
      }
      self.scanPair = pair
    }
  }
}
