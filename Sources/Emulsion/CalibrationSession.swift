import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers

struct CalibrationSample: Sendable {
  let label: String
  let reading: CalibrationReading
  let preview: CGImage
  let size: String

  static func read(_ url: URL, label: String) throws -> Self {
    guard url.isFileURL, let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      CGImageSourceGetType(source) as String? == UTType.tiff.identifier
    else { throw Scanner.Failure(tr("Cần tệp TIFF.", "Choose a TIFF file.")) }
    let image = try RasterIO.read(url)
    let reading = try CalibrationReading.measure(image)
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let thumb = try ColorEngine.render(
      Strip(image: image, frames: [frame]), frame: frame, adjust: Adjust(negative: false),
      maxSide: 640)
    let dpi = image.dpi.map { String(format: " · %.0f dpi", $0.x) } ?? ""
    return Self(
      label: label, reading: reading, preview: try RasterIO.cgImage(thumb),
      size: "\(image.width) × \(image.height) px" + dpi)
  }
}

@MainActor @Observable
final class CalibrationSession {
  typealias Capture = @MainActor (URL, CGRect, ScanMount, CalibrationProfile) async throws -> Void

  let studio: Studio
  let mount: ScanMount
  private let defaults: UserDefaults
  var draft: CalibrationProfile
  var selected = 0
  private(set) var saved: CalibrationProfile?
  private(set) var samples: [CalibrationSample] = []
  private(set) var run: CalibrationRun?
  private(set) var baseline: CalibrationProfile?
  private(set) var total = 0
  private(set) var cancelled = false
  private var measuredChoice: Int?

  var patch: CGRect? {
    guard studio.mount == mount else { return nil }
    return CalibrationRun.patch(in: studio.region, mount: mount)
  }

  var suggestion: Int? {
    guard let run, let baseline, !cancelled, studio.job == nil, studio.error == nil,
      draft.notch == baseline.notch,
      run == .focus ? draft.brightness == baseline.brightness : draft.focus == baseline.focus
    else { return nil }
    return measuredChoice
  }

  init(studio: Studio, defaults: UserDefaults = .standard) {
    self.studio = studio
    self.defaults = defaults
    mount = studio.mount
    let profile = CalibrationProfile.load(mount: studio.mount, defaults: defaults)
    saved = profile
    draft = CalibrationProfile(
      focus: studio.calibrationFocus ?? studio.mount.focus, brightness: studio.scanBrightness,
      notch: studio.mount == .holder ? studio.calibrationNotch ?? profile?.notch ?? 2 : nil)
  }

  func apply(save: Bool) {
    guard studio.job == nil, studio.mount == mount else { return }
    do {
      if save {
        try draft.save(mount: mount, defaults: defaults)
        saved = draft
      }
      studio.calibrationFocus = draft.focus
      studio.calibrationNotch = draft.notch
      studio.scanBrightness = draft.brightness
      studio.error = nil
    } catch { studio.error = error.localizedDescription }
  }

  func reset() {
    guard studio.job == nil, studio.mount == mount else { return }
    CalibrationProfile.remove(mount: mount, defaults: defaults)
    saved = nil
    studio.calibrationFocus = nil
    studio.calibrationNotch = nil
    studio.scanBrightness = mount == .glass ? 0 : -1
    studio.error = nil
    draft = CalibrationProfile(
      focus: mount.focus, brightness: studio.scanBrightness, notch: mount == .holder ? 2 : nil)
  }

  private func begin(_ kind: CalibrationRun?, count: Int) {
    studio.error = nil
    cancelled = false
    run = kind
    baseline = kind == nil ? nil : draft
    measuredChoice = nil
    samples = []
    selected = 0
    total = count
  }

  private func measure(_ file: URL, label: String) async throws {
    try Task.checkCancellation()
    let sample = try await background { try CalibrationSample.read(file, label: label) }
    try Task.checkCancellation()
    samples.append(sample)
    selected = samples.count - 1
  }

  func inspect(_ files: [URL]) {
    guard studio.job == nil, !files.isEmpty else { return }
    guard files.count <= 12 else {
      studio.error = tr("Chọn tối đa 12 TIFF mỗi lần.", "Choose up to 12 TIFFs at a time.")
      return
    }
    begin(nil, count: files.count)
    studio.start(tr("Đang đo ảnh", "Measuring TIFFs")) {
      defer { self.cancelled = Task.isCancelled }
      for (index, file) in files.enumerated() {
        self.studio.status = "\(index + 1)/\(files.count) · " + file.lastPathComponent
        try await self.measure(file, label: file.lastPathComponent)
      }
      self.selected = 0
    }
  }

  func scan(
    _ kind: CalibrationRun,
    capture: @escaping Capture = { file, patch, mount, profile in
      try await Scanner.capture(
        to: file, dpi: CalibrationRun.dpi, rect: patch, brightness: profile.brightness,
        mount: mount, focus: profile.focus)
    }
  ) {
    guard studio.job == nil, let patch else { return }
    let passes = kind.passes(draft)
    let current = kind == .focus ? draft.focus : draft.brightness
    begin(kind, count: passes.count)
    studio.start(tr("Chuẩn bị quét", "Preparing scanner")) {
      defer { self.cancelled = Task.isCancelled }
      let manager = FileManager.default
      let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try manager.createDirectory(
        at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      defer { try? manager.removeItem(at: folder) }
      try Task.checkCancellation()
      try await self.studio.quitMonitorIfRequested()
      for (index, pass) in passes.enumerated() {
        try Task.checkCancellation()
        guard self.studio.mount == self.mount else { throw CancellationError() }
        let file = folder.appendingPathComponent("\(index).tif")
        let label = tr("Nét", "Focus") + " \(pass.focus)  ·  TIFF \(pass.brightness)"
        self.studio.status = "\(index + 1)/\(passes.count) · " + label
        try await capture(file, patch, self.mount, pass)
        try await self.measure(file, label: label)
        try manager.removeItem(at: file)
      }
      try Task.checkCancellation()
      let choice = kind.suggest(self.samples.map(\.reading), current: current)
      self.measuredChoice = choice
      let values = kind == .focus ? CalibrationRun.focusValues : CalibrationRun.brightnessValues
      if let choice, let index = values.firstIndex(of: choice) { self.selected = index }
    }
  }
}
