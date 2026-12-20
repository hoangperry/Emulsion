import SwiftUI

extension Studio {
  func fullBorderScan(for region: CGRect) -> FullBorderScan? {
    let bed = previewRaster.map {
      let unit = 25.4 / Double(boardDPI)
      return CGRect(x: 0, y: 0, width: Double($0.width) * unit, height: Double($0.height) * unit)
    }
    return FullBorderScan(region, mount: mount, bed: bed)
  }

  func scanArea(for region: CGRect) -> CGRect {
    scanFullBorder ? fullBorderScan(for: region)?.area ?? .zero : region
  }

  func capturePreviewFrames(_ regions: [CGRect]) {
    capture(preview: false, batch: regions.count > 1, selection: regions)
  }

  func capture(preview: Bool, batch: Bool = false, selection: [CGRect]? = nil) {
    guard job == nil else { return }
    let mount = self.mount
    let resolution = preview ? previewDPI : dpi
    let brightness = preview ? 0 : scanBrightness
    let fullBorder = !preview && scanFullBorder
    if fullBorder && mount == .holder {
      error = FullBorderScan.holderHint
      return
    }
    // Proof selections are already expanded and projected onto the bed.
    let regions = selection ?? (batch ? candidates : [region]).map { scanArea(for: $0) }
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
        self.status = Self.scanProgress(
          preview: preview, index: i, total: destinations.count, dpi: resolution)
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
      } else {
        try await self.openCapture(destinations[0], mount: mount, fullBorder: fullBorder)
      }
    }
  }

  private func openCapture(_ file: URL, mount: ScanMount, fullBorder: Bool) async throws {
    if source != nil {
      openWhenReady(file, allowEdgeReading: mount != .holder, fullBorder: fullBorder)
    } else {
      status = tr("Đang tách khung", "Detecting frames")
      try await install(file, allowEdgeReading: mount != .holder, fullBorder: fullBorder)
    }
    scanning = false
  }

  private static func scanProgress(preview: Bool, index: Int, total: Int, dpi: Int) -> String {
    let label =
      preview
      ? tr("Xem trước", "Preview")
      : tr("Đang quét dải \(index+1)/\(total)", "Scanning strip \(index+1)/\(total)")
    return "\(label) · \(dpi) dpi"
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
    if mount == .holder { scanFullBorder = false }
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
