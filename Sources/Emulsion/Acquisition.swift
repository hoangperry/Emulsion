import SwiftUI

extension Studio {
  func capture(preview: Bool, batch: Bool = false) {
    guard job == nil else { return }
    let resolution = preview ? previewDPI : dpi
    let brightness = preview ? 0 : scanBrightness
    let regions = batch ? candidates : [region]
    let destinations: [URL]
    if preview {
      destinations = [preparePreview()]
    } else {
      guard !regions.isEmpty, regions.allSatisfy({ ScanArea.fits($0, dpi: resolution) }) else {
        error = "Vùng quét quá lớn hoặc không hợp lệ."
        return
      }
      guard let files = scanFiles(count: regions.count) else { return }
      destinations = files
    }
    error = nil
    start(preview ? "Đang quét xem trước" : "Đang quét phim") {
      let start = CFAbsoluteTimeGetCurrent()
      var completed: [URL] = []
      defer {
        if batch && !completed.isEmpty {
          NSWorkspace.shared.activateFileViewerSelecting(completed)
        }
      }
      defer { if preview { try? FileManager.default.removeItem(at: destinations[0]) } }
      try await self.quitMonitorIfRequested()
      for (i, file) in destinations.enumerated() {
        try Task.checkCancellation()
        self.status =
          preview
          ? "Xem trước · \(resolution) dpi"
          : "Đang quét dải \(i+1)/\(destinations.count) · \(resolution) dpi"
        try await Scanner.capture(
          to: file, dpi: resolution, rect: preview ? nil : regions[i], preview: preview,
          brightness: brightness)
        completed.append(file)
      }
      self.elapsed = String(
        format: "%.1f giây · %d dpi", CFAbsoluteTimeGetCurrent() - start, resolution)
      if brightness != 0 { self.elapsed += " · Độ sáng máy \(brightness)" }
      if preview {
        try await self.usePreview(destinations[0], dpi: resolution)
      } else {
        self.status = "Đang tách khung"
        try await self.install(destinations[0])
        self.scanning = false
      }
    }
  }

  private func preparePreview() -> URL {
    board = nil
    region = .zero
    candidates = []
    elapsed = ""
    previewClipped = false
    return FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".tif")
  }

  func usePreview(_ file: URL, dpi: Int) async throws {
    let (image, areas, clipped) = try await background {
      let raster = try RasterIO.read(file)
      let areas = BedDetector.regions(in: raster, dpi: dpi)
      return (try RasterIO.cgImage(raster), areas, BedDetector.hasRedClipping(raster))
    }
    try Task.checkCancellation()
    previewClipped = clipped
    board = image
    boardDPI = dpi
    candidates = areas
    region = areas.first ?? .zero
  }

  func rememberArea() {
    guard ScanArea.decode(ScanArea.values(region)) != nil else { return }
    remembered = region
    UserDefaults.standard.set(ScanArea.values(region), forKey: ScanArea.key)
  }

  private func scanFiles(count: Int) -> [URL]? {
    if count == 1 {
      let panel = NSSavePanel()
      panel.allowedContentTypes = [.tiff]
      panel.nameFieldStringValue = "GT-X900-\(Int(Date().timeIntervalSince1970)).tif"
      guard panel.runModal() == .OK, let file = panel.url else { return nil }
      return [file]
    }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Lưu các dải ở đây"
    guard panel.runModal() == .OK, let folder = panel.url else { return nil }
    let id = UUID().uuidString.prefix(8)
    return (1...count).map { folder.appendingPathComponent("GT-X900-\(id)-\($0).tif") }
  }

  private func quitMonitorIfRequested() async throws {
    guard releaseMonitor, let app = monitor else { return }
    guard app.terminate() else {
      throw Scanner.Failure("Không thể thoát Epson Scanner Monitor.")
    }
    for _ in 0..<40 where !app.isTerminated { try await Task.sleep(for: .milliseconds(100)) }
    guard app.isTerminated else { throw Scanner.Failure("Epson Scanner Monitor vẫn đang chạy.") }
  }
}
