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
    if preview {
      captureBedPreview()
      return
    }
    guard canStartScan() else { return }
    if scanFullBorder && mount == .holder {
      error = FullBorderScan.holderHint
      return
    }
    // Proof selections are already expanded and projected onto the bed.
    let regions = selection ?? (batch ? candidates : [region]).map { scanArea(for: $0) }
    guard let files = scanFiles(regions: regions) else { return }
    do {
      try startScan(ScanResumePlan(studio: self, regions: regions, files: files))
    } catch { self.error = error.localizedDescription }
  }

  func canStartScan() -> Bool {
    scanResume.refresh()
    guard !scanResume.hasQueue else {
      error = tr(
        "Hãy tiếp tục hoặc bỏ hàng đợi trước khi quét mới.",
        "Resume or forget the existing queue before starting another scan.")
      return false
    }
    return filmFormat.supports(mount)
  }

  private func captureBedPreview() {
    let mount = self.mount
    let format = filmFormat
    let resolution = previewDPI
    let focus = calibrationFocus
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".tif")
    clearPreview()
    error = nil
    start(tr("Đang quét xem trước", "Scanning preview") + " · \(resolution) dpi") {
      defer { try? FileManager.default.removeItem(at: file) }
      let start = CFAbsoluteTimeGetCurrent()
      try await self.quitMonitorIfRequested()
      try await Scanner.capture(
        to: file, dpi: resolution, rect: nil, preview: true, mount: mount, focus: focus)
      guard self.mount == mount, self.filmFormat == format else { return }
      self.elapsed = String(
        format: "%.1f s · %d dpi", CFAbsoluteTimeGetCurrent() - start, resolution)
      try await self.usePreview(file, dpi: resolution)
    }
  }

  func startScan(_ plan: ScanResumePlan, confirmation: ScanResumeStore.Confirmation = .new) {
    guard job == nil, plan.mount == mount, plan.format == filmFormat else { return }
    if !scanResume.accepts(confirmation, for: plan) {
      error = tr("Căn lại phim và quét xem trước.", "Realign the film and scan a new preview.")
      return
    }
    error = nil
    elapsed = ""
    start(tr("Kiểm tra hàng đợi", "Checking scan queue")) {
      let start = CFAbsoluteTimeGetCurrent()
      var saved = [URL]()
      defer {
        if plan.pair == nil && plan.steps.count > 1 && !saved.isEmpty {
          NSWorkspace.shared.activateFileViewerSelecting(saved)
        }
      }
      try await self.scanResume.run(
        plan, confirmation: confirmation,
        prepare: { try await self.quitMonitorIfRequested() },
        perform: { step, rect, index, total in
          let kind = step.infrared ? "IR" : "RGB · \(step.brightness)"
          self.status =
            index == 0
            ? tr("Kiểm tra hỗ trợ IR", "Checking infrared support")
            : tr("Đang quét", "Scanning") + " \(index)/\(total) · \(plan.dpi) dpi · " + kind
          try await Scanner.capture(
            to: step.url, dpi: plan.dpi, rect: rect, brightness: step.brightness,
            mount: plan.mount, focus: plan.settings.focus, infrared: step.infrared,
            probe: index == 0)
          if index != 0 { saved.append(plan.steps[index - 1].url) }
        })
      try Task.checkCancellation()
      guard self.mount == plan.mount, self.filmFormat == plan.format else { return }
      self.elapsed = String(format: "%.1f s · %d dpi", CFAbsoluteTimeGetCurrent() - start, plan.dpi)
      if plan.settings.brightness != 0 { self.elapsed += " · TIFF \(plan.settings.brightness)" }
      if let pair = plan.pair {
        try self.scanResume.forget()
        self.scanPair = pair
      } else {
        try await self.openCapture(
          plan.steps[0].url, mount: plan.mount, fullBorder: plan.fullBorder)
        try self.scanResume.forget()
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

  func clearPreview() {
    scanResume.clearAlignment()
    previewRaster = nil
    board = nil
    region = .zero
    candidates = []
    elapsed = ""
    previewClipped = false
  }

  func resetForMount(defaults: UserDefaults = .standard) {
    clearPreview()
    if mount == .holder || !filmFormat.is35mm { scanFullBorder = false }
    error = nil
    dpi = filmFormat.suggestedDPI(for: mount)
    let profile = CalibrationProfile.load(mount: mount, defaults: defaults)
    calibrationFocus = profile?.focus
    calibrationNotch = profile?.notch
    scanBrightness = profile?.brightness ?? (mount == .glass ? 0 : -1)
    remembered = ScanArea.decode(
      defaults.array(forKey: filmFormat.areaKey(mount)) as? [Double] ?? [], mount: mount)
  }

  func usePreview(_ file: URL, dpi: Int) async throws {
    let mount = self.mount
    let format = filmFormat
    let (image, areas, clipped, raster) = try await background {
      let raster = try RasterIO.read(file)
      let areas = BedDetector.regions(in: raster, dpi: dpi, mount: mount, format: format)
      return (try RasterIO.cgImage(raster), areas, BedDetector.hasRedClipping(raster), raster)
    }
    try Task.checkCancellation()
    guard self.mount == mount, self.filmFormat == format else { return }
    scanResume.inspectPreview(raster, dpi: dpi, mount: mount, format: format)
    previewClipped = clipped
    previewRaster = raster
    board = image
    boardDPI = dpi
    candidates = areas
    region = format == .eightTen ? CGRect(origin: .zero, size: mount.bedSize) : areas.first ?? .zero
  }

  func rememberArea(defaults: UserDefaults = .standard) {
    guard mount.contains(region) else { return }
    remembered = region
    defaults.set(ScanArea.values(region), forKey: filmFormat.areaKey(mount))
  }

  private func scanFiles(regions: [CGRect]) -> [URL]? {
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
