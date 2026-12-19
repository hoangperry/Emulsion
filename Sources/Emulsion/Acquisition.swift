import SwiftUI

extension Studio {
  func capturePreviewFrames(_ regions: [CGRect]) {
    capture(preview: false, batch: regions.count > 1, selection: regions)
  }

  func capture(preview: Bool, batch: Bool = false, selection: [CGRect]? = nil) {
    guard job == nil else { return }
    let mount = self.mount
    let resolution = preview ? previewDPI : dpi
    let brightness = preview ? 0 : scanBrightness
    let regions = selection ?? (batch ? candidates : [region])
    let focus = calibrationFocus
    guard let destinations = scanFiles(preview: preview, regions: regions) else { return }
    error = nil
    let title =
      preview
      ? tr("Đang quét xem trước", "Scanning preview") : tr("Đang quét phim", "Scanning film")
    start(title) {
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
        let label =
          preview
          ? tr("Xem trước", "Preview")
          : tr(
            "Đang quét dải \(i+1)/\(destinations.count)",
            "Scanning strip \(i+1)/\(destinations.count)")
        self.status = "\(label) · \(resolution) dpi"
        try await Scanner.capture(
          to: file, dpi: resolution, rect: preview ? nil : regions[i], preview: preview,
          brightness: brightness, mount: mount, focus: focus)
        completed.append(file)
      }
      guard self.mount == mount else { return }
      self.elapsed = String(
        format: "%.1f s · %d dpi", CFAbsoluteTimeGetCurrent() - start, resolution)
      if brightness != 0 { self.elapsed += " · TIFF \(brightness)" }
      if preview {
        try await self.usePreview(destinations[0], dpi: resolution)
      } else if self.source != nil {
        self.openWhenReady(destinations[0], allowEdgeReading: mount != .holder)
        self.scanning = false
      } else {
        self.status = tr("Đang tách khung", "Detecting frames")
        try await self.install(destinations[0], allowEdgeReading: mount != .holder)
        self.scanning = false
      }
    }
  }

  private func clearPreview() {
    previewRaster = nil
    board = nil
    region = .zero
    candidates = []
    elapsed = ""
    previewClipped = false
  }

  func resetForMount(defaults: UserDefaults = .standard) {
    clearPreview()
    error = nil
    dpi = mount == .glass ? 1200 : 2400
    let profile = CalibrationProfile.load(mount: mount, defaults: defaults)
    calibrationFocus = profile?.focus
    calibrationNotch = profile?.notch
    scanBrightness = profile?.brightness ?? (mount == .glass ? 0 : -1)
    remembered = ScanArea.decode(
      defaults.array(forKey: mount.areaKey) as? [Double] ?? [], mount: mount)
  }

  func usePreview(_ file: URL, dpi: Int) async throws {
    let mount = self.mount
    let (image, areas, clipped, raster) = try await background {
      let raster = try RasterIO.read(file)
      let areas = BedDetector.regions(in: raster, dpi: dpi, mount: mount)
      return (try RasterIO.cgImage(raster), areas, BedDetector.hasRedClipping(raster), raster)
    }
    try Task.checkCancellation()
    guard self.mount == mount else { return }
    previewClipped = clipped
    previewRaster = raster
    board = image
    boardDPI = dpi
    candidates = areas
    region = areas.first ?? .zero
  }

  func rememberArea(defaults: UserDefaults = .standard) {
    guard mount.contains(region) else { return }
    remembered = region
    defaults.set(ScanArea.values(region), forKey: mount.areaKey)
  }

  private func scanFiles(preview: Bool, regions: [CGRect]) -> [URL]? {
    if preview {
      clearPreview()
      return [
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".tif")
      ]
    }
    guard !regions.isEmpty, regions.allSatisfy({ ScanArea.fits($0, dpi: dpi, mount: mount) }) else {
      error = tr("Vùng quét quá lớn hoặc không hợp lệ.", "The scan area is too large or invalid.")
      return nil
    }
    let count = regions.count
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
    panel.prompt = tr("Lưu các dải ở đây", "Save Strips Here")
    guard panel.runModal() == .OK, let folder = panel.url else { return nil }
    let id = UUID().uuidString.prefix(8)
    return (1...count).map { folder.appendingPathComponent("GT-X900-\(id)-\($0).tif") }
  }

  func quitMonitorIfRequested() async throws {
    guard releaseMonitor, let app = monitor else { return }
    guard app.terminate() else {
      throw Scanner.Failure(
        tr("Không thể thoát Epson Scanner Monitor.", "Could not quit Epson Scanner Monitor."))
    }
    for _ in 0..<40 where !app.isTerminated { try await Task.sleep(for: .milliseconds(100)) }
    guard app.isTerminated else {
      throw Scanner.Failure(
        tr("Epson Scanner Monitor vẫn đang chạy.", "Epson Scanner Monitor is still running."))
    }
  }
}
