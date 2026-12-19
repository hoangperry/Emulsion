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
        variant("Sáng", \.exposure, 2), variant("Tối", \.exposure, -2),
        variant("Mềm", \.contrast, -1), variant("Gắt", \.contrast, 1),
        variant("Nhạt", \.saturation, -2), variant("Đậm", \.saturation, 2),
      ]
      : [
        variant("Cyan", \.cyan, 1), variant("Đỏ", \.cyan, -1),
        variant("Magenta", \.magenta, 1), variant("Lục", \.magenta, -1),
        variant("Vàng", \.yellow, 1), variant("Lam", \.yellow, -1),
      ]
    return [("Hiện tại", base)] + changes
  }
}
struct Snapshot: Equatable {
  let id: UUID
  let index: Int
  let adjust: Adjust
  let mode: Int
  let step: Double
  let rect: CGRect
}

@MainActor @Observable final class Studio {
  var source: URL?
  var strip: Strip?
  var frames: [Frame] = []
  var edits: [Adjust] = []
  var thumbs: [CGImage?] = []
  var originalThumbs: [CGImage] = []
  var initialAdjust = Adjust()
  var included: [Bool] = []
  var histogram: Histogram?
  var overview: CGImage?
  var timing = ""
  var reference: CGImage?
  var referenceIndex = -1
  var prior: Adjust?
  var previewClipped = false
  var boardDPI = 75
  var previewDPI = 75
  var candidates: [CGRect] = []
  var remembered = ScanArea.decode(
    UserDefaults.standard.array(forKey: ScanArea.key) as? [Double] ?? [])
  var elapsed = ""
  var proofs: [CGImage] = []
  var index = 0 {
    didSet { if oldValue != index { clearProofs() } }
  }
  var id = UUID()
  var mode = 0
  var step = 0.12
  var job: Task<Void, Never>?
  var status = ""
  var error: String?
  var scanning = false
  var releaseMonitor = false
  static let monitorID = "com.epson.scannermonitor"
  var monitor: NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: Self.monitorID).first
  }
  func clearProofs() {
    proofs = []
    histogram = nil
  }
  func resetComparison() {
    clearProofs()
    reference = nil
    referenceIndex = -1
    prior = nil
    id = UUID()
  }
  var board: CGImage?
  var region = CGRect.zero
  var dpi = 1200
  var scanBrightness = 0
  var adjust: Adjust {
    get { edits.indices.contains(index) ? edits[index] : Adjust() }
    set { if edits.indices.contains(index) { edits[index] = newValue } }
  }
  var snapshot: Snapshot {
    Snapshot(
      id: id, index: index, adjust: adjust, mode: mode, step: step,
      rect: frames.indices.contains(index) ? frames[index].rect : .zero)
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
    panel.allowedContentTypes = [.tiff, .png, .jpeg]
    if panel.runModal() == .OK, let url = panel.url { load(url) }
  }
  func load(_ url: URL, recipe: URL? = nil) {
    start("Đang tách khung") {
      try await self.install(url)
      if let recipe { try await self.applyRecipe(recipe) }
    }
  }
  func install(_ url: URL) async throws {
    let positive = ["jpg", "jpeg", "png"].contains(url.pathExtension.lowercased())
    let started = CFAbsoluteTimeGetCurrent()
    let roll = try await background {
      let image = try RasterIO.read(url)
      if positive {
        return Strip(
          image: image,
          frames: [Frame(rect: CGRect(x: 0, y: 0, width: image.width, height: image.height))])
      }
      return StripDetector.detect(image)
    }
    try Task.checkCancellation()
    let initial = Array(repeating: Adjust(negative: !positive), count: roll.frames.count)
    let images = try await RenderPool.thumbnails(roll, frames: roll.frames, edits: initial)
    try Task.checkCancellation()
    timing = String(
      format: "Mở và tách khung · %.0f ms", (CFAbsoluteTimeGetCurrent() - started) * 1000)
    originalThumbs = images
    overview = nil
    initialAdjust = Adjust(negative: !positive)
    resetComparison()
    included = Array(repeating: true, count: images.count)
    index = 0
    source = url
    strip = roll
    frames = roll.frames
    thumbs = images.map { $0 }
    edits = initial
    mode = 0
  }
  func refresh() async {
    guard let strip, frames.indices.contains(index) else { return }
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
        edits: values, size: values.count == 1 ? 1800 : 540, measure: true)
      guard !Task.isCancelled, snap == snapshot else { return }
      proofs = result.map(\.image)
      histogram = result.first?.histogram
      if let first = result.first {
        let thumb = try await RenderPool.thumbnails(strip, frames: [frame], edits: [snap.adjust])
        guard !Task.isCancelled, snap == snapshot else { return }
        thumbs[index] = thumb.first ?? first.image
      }
    } catch is CancellationError {} catch { self.error = error.localizedDescription }
  }
  func save(all: Bool, jpeg: Bool, selected: Bool = false) {
    guard strip != nil, let source else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.prompt = "Xuất vào đây"
    guard panel.runModal() == .OK, let folder = panel.url else { return }
    let indices = selected ? selectedIndices : (all ? Array(frames.indices) : [index])
    let base = source.deletingPathExtension().lastPathComponent
    let destination = folder.appendingPathComponent(base + "-" + UUID().uuidString.prefix(6))
    start("Đang xuất ảnh") {
      try await self.export(indices: indices, jpeg: jpeg, to: destination)
      NSWorkspace.shared.open(destination)
    }
  }
  func export(indices: [Int], jpeg: Bool, to destination: URL) async throws {
    let frames = self.frames
    let edits = self.edits
    guard let strip, destination.isFileURL, !indices.isEmpty, frames.count == edits.count,
      indices.allSatisfy(frames.indices.contains)
    else { throw CocoaError(.fileWriteUnknown) }
    let manager = FileManager.default
    let temp = destination.deletingLastPathComponent().appendingPathComponent(
      ".emulsion-" + UUID().uuidString)
    try manager.createDirectory(
      at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { if manager.fileExists(atPath: temp.path) { try? manager.removeItem(at: temp) } }
    for i in indices {
      try Task.checkCancellation()
      status = "Đang xuất khung \(i+1)"
      try await background {
        let result = try ColorEngine.render(strip, frame: frames[i], adjust: edits[i], maxSide: 0)
        let name = String(format: "%02d", i + 1) + (frames[i].partial ? "-partial" : "")
        try RasterIO.write(result, to: temp.appendingPathComponent(name + (jpeg ? ".jpg" : ".tif")))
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
    start("Đang so khớp với bản lab") {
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
