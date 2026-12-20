import SwiftUI
import UniformTypeIdentifiers

func background<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
  let worker = Task.detached(priority: .userInitiated, operation: operation)
  return try await withTaskCancellationHandler {
    try await worker.value
  } onCancel: {
    worker.cancel()
  }
}

enum Proof {
  static func variants(_ base: Adjust, tone: Bool, step: Double) -> [(String, Adjust)] {
    func variant(_ label: String, _ key: WritableKeyPath<Adjust, Double>, _ factor: Double)
      -> (String, Adjust)
    {
      var next = base
      let range: ClosedRange<Double> =
        key == \.exposure
        ? -3...3 : key == \.contrast ? 0.2...2 : key == \.saturation ? 0...2 : -1...1
      next[keyPath: key] = min(
        range.upperBound, max(range.lowerBound, base[keyPath: key] + step * factor))
      return (label, next)
    }

    let changes =
      tone
      ? [
        variant(tr("Sáng", "Brighter"), \.exposure, 2),
        variant(tr("Tối", "Darker"), \.exposure, -2),
        variant(tr("Mềm", "Less Contrast"), \.contrast, -1),
        variant(tr("Gắt", "More Contrast"), \.contrast, 1),
        variant(tr("Nhạt", "Less Saturation"), \.saturation, -2),
        variant(tr("Đậm", "More Saturation"), \.saturation, 2),
      ]
      : [
        variant("Cyan", \.cyan, 1), variant(tr("Đỏ", "Red"), \.cyan, -1),
        variant("Magenta", \.magenta, 1), variant(tr("Lục", "Green"), \.magenta, -1),
        variant(tr("Vàng", "Yellow"), \.yellow, 1), variant(tr("Lam", "Blue"), \.yellow, -1),
      ]
    return [(tr("Hiện tại", "Current"), base)] + changes
  }
}
struct Snapshot: Equatable {
  let id: UUID
  let index: Int
  let adjust: Adjust
  let mode: Int
  let step: Double
  let rect: CGRect
  let actualPixels: Bool
}

enum ExportFormat: Sendable {
  case tiff, jpeg, both

  var extensions: [String] {
    switch self {
    case .tiff: ["tif"]
    case .jpeg: ["jpg"]
    case .both: ["tif", "jpg"]
    }
  }
}

@MainActor @Observable final class Studio {
  var source: URL?
  var strip: Strip?
  var filmLabel = FilmLabel()
  var useFilmNumbers = false
  var proofRoll = ProofRoll()
  var proofArchive = ProofArchive()
  var resumeProof = false
  let scanResume = ScanResumeStore()
  var pendingFormat = FilmFormat.standard
  var installedFormat = FilmFormat.standard
  var filmFormat = FilmFormat.standard {
    didSet { if oldValue != filmFormat { resetForFormat() } }
  }
  var proofTitle = ""
  var frames: [Frame] = []
  var edits: [Adjust] = []
  var thumbs: [CGImage?] = []
  var originalThumbs: [CGImage] = []
  var initialAdjust = Adjust()
  var included: [Bool] = []
  var histogram: Histogram?
  var overview: CGImage?
  private var openMilliseconds: Double?
  var timing: String {
    guard let openMilliseconds else { return "" }
    return String(
      format: tr("Mở và tách khung · %.0f ms", "Open and detect frames · %.0f ms"), openMilliseconds
    )
  }
  var reference: CGImage?
  var referenceIndex = -1
  var prior: Adjust?
  var previewClipped = false
  var boardDPI = 75
  var previewDPI = 75
  var pinnedAreas: [CGRect] = []
  var detectedAreas: [CGRect] = []
  var remembered = ScanArea.decode(
    UserDefaults.standard.array(forKey: ScanArea.key) as? [Double] ?? [])
  var elapsed = ""
  var proofs: [CGImage] = []
  var index = 0 {
    didSet { if oldValue != index { clearProofs() } }
  }
  var id = UUID()
  var mode = 0 {
    didSet { if mode != 0 { actualPixels = false } }
  }
  var actualPixels = false
  private(set) var rendered: Snapshot?
  var canInspect: Bool {
    guard frames.indices.contains(index) else { return false }
    let rect = strip?.outputRect(frames[index], edit: adjust) ?? frames[index].rect.integral
    return !rect.isEmpty && rect.width * rect.height <= 32_000_000
  }
  var nativeReady: Bool { snapshot.actualPixels && rendered == snapshot }
  var autoUndo: AutoUndo?
  var step = 0.12
  var job: Task<Void, Never>?
  var status = ""
  var error: String?
  var scanning = false
  var panel: StudioPanel?
  var pendingImage: URL?
  var pendingCamera = false
  var pendingEdges = true
  var pendingFullBorder = false
  var scanFullBorder = false
  var cameraNegative = false
  var allowEdgeReading = true
  var edgeReading: EdgeReading?
  var readingEdges = false
  var edgeError: String?
  var edgeTask: Task<Void, Never>?
  var previewRaster: Raster?
  var calibrationNotch: Int?
  var calibrationFocus = CalibrationProfile.load(mount: .glass)?.focus
  var scanPair: ScanPair?
  var releaseMonitor = false
  static let monitorID = "com.epson.scannermonitor"
  var monitor: NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: Self.monitorID).first
  }
  func clearProofs() {
    actualPixels = false
    rendered = nil
    proofs = []
    histogram = nil
  }
  func resetComparison() {
    clearProofs()
    autoUndo = nil
    reference = nil
    referenceIndex = -1
    prior = nil
    id = UUID()
  }
  var board: CGImage?
  var region = CGRect.zero
  var dpi = 1200
  var mount: ScanMount = .glass {
    didSet { if oldValue != mount { resetForMount() } }
  }
  var scanBrightness = CalibrationProfile.load(mount: .glass)?.brightness ?? 0
  var adjust: Adjust {
    get { edits.indices.contains(index) ? edits[index] : Adjust() }
    set { if edits.indices.contains(index) { edits[index] = newValue } }
  }
  var snapshot: Snapshot {
    Snapshot(
      id: id, index: index, adjust: adjust, mode: mode, step: step,
      rect: frames.indices.contains(index) ? frames[index].rect : .zero,
      actualPixels: mode == 0 && actualPixels && canInspect)
  }
  func start(_ message: String, _ action: @escaping @MainActor () async throws -> Void) {
    guard job == nil else { return }
    status = message
    job = Task {
      defer {
        job = nil
        status = ""
      }
      do { try await action() } catch is CancellationError {} catch {
        self.error = error.localizedDescription
      }
    }
  }
  func open() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = CameraImport.formats
    let choice = FormatChoice(filmFormat)
    panel.accessoryView = NSHostingView(rootView: ImportFormatPicker(choice: choice))
    panel.isAccessoryViewDisclosed = true
    if panel.runModal() == .OK, let url = panel.url { openWhenReady(url, format: choice.value) }
  }
  func load(
    _ url: URL, recipe: URL? = nil, cameraNegative: Bool = false, allowEdgeReading: Bool = true,
    fullBorder: Bool = false, format: FilmFormat? = nil
  ) {
    let selectedFormat = format ?? filmFormat
    start(tr("Đang tách khung", "Detecting frames")) {
      let saved = if let recipe { try await Recipe.read(recipe) } else { nil as Recipe? }
      try await self.install(
        url, cameraNegative: cameraNegative, allowEdgeReading: allowEdgeReading,
        fullBorder: fullBorder, format: saved?.format ?? selectedFormat)
      if let saved { try await self.applyRecipe(saved) }
    }
  }

  func install(
    _ url: URL, cameraNegative: Bool = false, restoring: LibraryStrip? = nil,
    allowEdgeReading: Bool = true, fullBorder: Bool = false, format: FilmFormat? = nil
  ) async throws {
    let selectedFormat = restoring.map { $0.format ?? .standard } ?? format ?? filmFormat
    let raw = CameraImport.isRaw(url)
    let camera = raw || (restoring?.cameraNegative ?? cameraNegative)
    let positive =
      !camera && ["jpg", "jpeg", "png", "heic", "heif"].contains(url.pathExtension.lowercased())
    let started = CFAbsoluteTimeGetCurrent()
    let roll = try await background {
      try Self.readStrip(url, cameraNegative: camera, format: selectedFormat)
    }
    try Task.checkCancellation()
    let startingGrade = Adjust(
      negative: !positive, autoColor: positive ? nil : true,
      fullBorder: !positive && selectedFormat.is35mm && fullBorder ? true : nil)
    let initial = Array(repeating: startingGrade, count: roll.frames.count)
    let images = try await RenderPool.thumbnails(roll, frames: roll.frames, edits: initial)
    try Task.checkCancellation()
    let saved = try await restoring?.decoded(for: roll)
    let display: [CGImage]
    if let saved {
      try RollBalance.validate(
        saved.edits, source: url, cameraNegative: camera, format: selectedFormat,
        label: saved.filmLabel ?? FilmLabel())
      display = try await RenderPool.thumbnails(roll, frames: saved.frames, edits: saved.edits)
    } else {
      display = images
    }
    try Task.checkCancellation()
    openMilliseconds = (CFAbsoluteTimeGetCurrent() - started) * 1000
    originalThumbs = images
    overview = nil
    initialAdjust = startingGrade
    resetComparison()
    included = saved?.included ?? Array(repeating: true, count: images.count)
    index = restoring?.index ?? 0
    source = url
    strip = roll
    self.cameraNegative = camera
    installedFormat = selectedFormat
    self.allowEdgeReading =
      selectedFormat == .standard && (restoring?.allowEdgeReading ?? allowEdgeReading)
    filmLabel = saved?.filmLabel ?? FilmLabel()
    useFilmNumbers = restoring?.useFilmNumbers ?? false
    frames = saved?.frames ?? roll.frames
    thumbs = display.map { $0 }
    edits = saved?.edits ?? initial
    mode = display.count > 1 ? Self.lightTable : 0
    readFilmEdges(automatic: !positive && saved == nil)
  }
  func refresh() async {
    guard let strip, frames.indices.contains(index) else { return }
    if mode == Self.lightTable {
      clearProofs()
      return
    }
    let snap = snapshot
    let frame = frames[index]
    let variants = Proof.variants(adjust, tone: mode == 2, step: step)
    let values = mode == 1 || mode == 2 ? variants.map(\.1) : [adjust]
    do {
      if mode == 3, overview == nil {
        let image = try await background {
          let full = Frame(
            rect: CGRect(x: 0, y: 0, width: strip.image.width, height: strip.image.height))
          return try RasterIO.cgImage(
            ColorEngine.render(strip, frame: full, adjust: Adjust(negative: false), maxSide: 3400))
        }
        guard !Task.isCancelled, snap == snapshot else { return }
        overview = image
      }
      try await Task.sleep(for: .milliseconds(35))
      let result = try await RenderPool.render(
        strip, frames: Array(repeating: frame, count: values.count),
        edits: values, size: snap.actualPixels ? 0 : (values.count == 1 ? 1800 : 540),
        measure: true, individualPhoto: snap.mode == 0)
      guard !Task.isCancelled, snap == snapshot else { return }
      proofs = result.map(\.image)
      rendered = snap
      histogram = result.first?.histogram
      if let first = result.first {
        let thumb = try await RenderPool.thumbnails(strip, frames: [frame], edits: [snap.adjust])
        guard !Task.isCancelled, snap == snapshot else { return }
        thumbs[index] = thumb.first ?? first.image
      }
    } catch is CancellationError {} catch {
      guard snap == snapshot else { return }
      actualPixels = false
      self.error = error.localizedDescription
    }
  }
}

extension Studio {
  func save(all: Bool, format: ExportFormat, selected: Bool = false) {
    guard strip != nil, let source else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = tr("Xuất vào đây", "Export Here")
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    let indices = selected ? selectedIndices : (all ? Array(frames.indices) : [index])
    let base = source.deletingPathExtension().lastPathComponent
    let destination = folder.appendingPathComponent(base + "-" + UUID().uuidString.prefix(6))
    start(tr("Đang xuất ảnh", "Exporting images")) {
      try await self.export(indices: indices, format: format, to: destination)
      NSWorkspace.shared.open(destination)
    }
  }
  func export(indices: [Int], format: ExportFormat, to destination: URL) async throws {
    let frames = self.frames
    let edits = self.edits
    guard let strip, destination.isFileURL, !indices.isEmpty, frames.count == edits.count,
      indices.allSatisfy(frames.indices.contains), Set(indices).count == indices.count
    else { throw CocoaError(.fileWriteUnknown) }
    let numbers = indices.map {
      useFilmNumbers ? filmLabel.exportNumber(at: $0, count: frames.count) : $0 + 1
    }
    guard !useFilmNumbers || (filmLabel.isValid && numbers.allSatisfy((0...99).contains)) else {
      throw Scanner.Failure(
        tr(
          "Số khung phải từ 00 đến 99. Sửa số trong Bảng ảnh hoặc tắt đặt tên theo phim.",
          "Film numbers must be 00–99. Adjust numbering in Contact Sheet or turn off Use film numbers."
        ))
    }
    let manager = FileManager.default
    let temp = destination.deletingLastPathComponent().appendingPathComponent(
      ".emulsion-" + UUID().uuidString)
    try manager.createDirectory(
      at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { if manager.fileExists(atPath: temp.path) { try? manager.removeItem(at: temp) } }
    for (i, number) in zip(indices, numbers) {
      try Task.checkCancellation()
      status = tr("Đang xuất khung \(number)", "Exporting frame \(number)")
      let fileNumber =
        useFilmNumbers
        ? filmLabel.exportName(at: i, count: frames.count) : String(format: "%02d", number)
      try await background {
        let result = try edits[i].framed(
          ColorEngine.render(strip, frame: frames[i], adjust: edits[i], maxSide: 0))
        let name = fileNumber + (frames[i].partial ? "-partial" : "")
        for ext in format.extensions {
          try Task.checkCancellation()
          try RasterIO.write(result, to: temp.appendingPathComponent(name + "." + ext))
        }
      }
    }
    try Task.checkCancellation()
    try manager.moveItem(at: temp, to: destination)
  }
  func matchReference() {
    guard let strip else { return }
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.jpeg, .png, .tiff]
    guard panel.runModal() == .OK, let file = panel.url else { return }
    let frame = frames[index]
    let value = adjust
    start(tr("Đang so khớp với bản lab", "Matching the lab scan")) {
      let (match, preview) = try await background {
        let other = try RasterIO.read(file)
        let fit = try ReferenceMatch.fit(strip, frame: frame, adjust: value, reference: other)
        let full = Frame(rect: CGRect(x: 0, y: 0, width: other.width, height: other.height))
        let raster = try ColorEngine.render(
          Strip(image: other, frames: [full]), frame: full,
          adjust: Adjust(negative: false), maxSide: 1600)
        return (fit, try RasterIO.cgImage(raster))
      }
      try Task.checkCancellation()
      self.reference = preview
      self.referenceIndex = self.index
      self.prior = value
      self.adjust = match
      self.mode = 4
    }
  }
}
