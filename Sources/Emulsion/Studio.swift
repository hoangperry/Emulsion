import SwiftUI
import UniformTypeIdentifiers

private func background<T:Sendable>(_ fn:@escaping @Sendable () throws -> T) async throws -> T {
    let worker = Task.detached(priority:.userInitiated, operation:fn)
    return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
}

enum Proof {
    static func variants(_ a: Adjust, tone: Bool, step: Double) -> [(String, Adjust)] {
        let changes: [(String, WritableKeyPath<Adjust, Double>, Double)] = tone
        ? [("Sáng",\.exposure,2), ("Tối",\.exposure,-2), ("Mềm",\.contrast,-1),
           ("Gắt",\.contrast,1), ("Nhạt",\.saturation,-2), ("Đậm",\.saturation,2)]
        : [("Cyan",\.cyan,1),("Đỏ",\.cyan,-1),("Magenta",\.magenta,1),
           ("Lục",\.magenta,-1),("Vàng",\.yellow,1),("Lam",\.yellow,-1)]
        return [("Hiện tại",a)] + changes.map { label,key,factor in
            var next = a
            let range: ClosedRange<Double> = key == \.exposure ? -3...3 :
                key == \.contrast ? 0.2...2 : key == \.saturation ? 0...2 : -1...1
            next[keyPath:key] = min(range.upperBound,max(range.lowerBound,a[keyPath:key] + step*factor))
            return (label,next)
        }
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
    var thumbs: [CGImage] = []
    var proofs: [CGImage] = []
    var index = 0
    var id = UUID()
    var mode = 0
    var step = 0.12
    var job: Task<Void,Never>?
    var status = ""
    var error: String?
    var scanning = false
    var releaseMonitor = false
    static let monitorID = "com.epson.scannermonitor"
    var monitor: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier:Self.monitorID).first
    }
    var board: CGImage?
    var region = CGRect.zero
    var dpi = 1200
    var adjust: Adjust {
        get { edits.indices.contains(index) ? edits[index] : Adjust() }
        set { if edits.indices.contains(index) { edits[index] = newValue } }
    }
    var snapshot: Snapshot {
        Snapshot(id:id, index:index, adjust:adjust, mode:mode, step:step,
                 rect:frames.indices.contains(index) ? frames[index].rect : .zero)
    }
    func start(_ message: String, _ action: @escaping @MainActor () async throws -> Void) {
        guard job == nil else { return }
        status = message
        job = Task {
            defer { job = nil; status = "" }
            do { try await action() }
            catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }
    func open() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.tiff,.png]
        if p.runModal() == .OK, let url = p.url { load(url) }
    }
    func load(_ url: URL) {
        start("Đang tách khung") { try await self.install(url) }
    }
    func install(_ url: URL) async throws {
        let (roll,images) = try await background {
            let roll = StripDetector.detect(try RasterIO.read(url))
            let images = try roll.frames.map {
                try RasterIO.cgImage(ColorEngine.render(roll,frame:$0,adjust:Adjust(),maxSide:210))
            }
            return (roll,images)
        }
        try Task.checkCancellation()
        index = 0
        source = url
        strip = roll
        frames = roll.frames
        thumbs = images
        edits = Array(repeating:Adjust(),count:frames.count)
        proofs = []
        mode = 0
        id = UUID()
    }
    func refresh() async {
        guard let strip, frames.indices.contains(index) else { return }
        let snap = snapshot, frame = frames[index]
        let variants = Proof.variants(adjust,tone:mode == 2,step:step)
        let values = mode == 0 ? [adjust] : variants.map(\.1)
        do {
            try await Task.sleep(for:.milliseconds(65))
            let task = Task.detached(priority:.userInitiated) {
                try values.map { value in
                    try RasterIO.cgImage(ColorEngine.render(strip,frame:frame,adjust:value,
                                                           maxSide:values.count == 1 ? 1600 : 540))
                }
            }
            let result = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            guard !Task.isCancelled, snap == snapshot else { return }
            proofs = result
        } catch is CancellationError { }
        catch { self.error = error.localizedDescription }
    }
    func save(all: Bool, jpeg: Bool) {
        guard let strip, let source else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Xuất vào đây"
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let indices = all ? Array(frames.indices) : [index]
        let base = source.deletingPathExtension().lastPathComponent
        let ext = jpeg ? "jpg" : "tif"
        let destination = folder.appendingPathComponent(base + "-" + UUID().uuidString.prefix(6))
        start("Đang xuất ảnh") { [frames, edits] in
            try FileManager.default.createDirectory(at:destination,withIntermediateDirectories:false)
            for i in indices {
                try Task.checkCancellation()
                self.status = "Đang xuất khung \(i+1)"
                try await background {
                    let result = try ColorEngine.render(strip,frame:frames[i],adjust:edits[i],maxSide:0)
                    let name = String(format:"%02d",i+1) + (frames[i].partial ? "-partial" : "")
                    try RasterIO.write(result,to:destination.appendingPathComponent(name+"."+ext))
                }
            }
            NSWorkspace.shared.open(destination)
        }
    }
    func capture(preview: Bool) {
        let file: URL
        if preview {
            file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".tif")
            board = nil
            region = .zero
        } else {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.tiff]
            panel.nameFieldStringValue = "GT-X900-\(Int(Date().timeIntervalSince1970)).tif"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            file = url
        }
        let rect = preview ? nil : region
        let resolution = preview ? 150 : dpi
        start(preview ? "Đang quét xem trước" : "Đang quét phim") {
            defer { if preview { try? FileManager.default.removeItem(at:file) } }
            if self.releaseMonitor, let app = self.monitor, let location = app.bundleURL {
                guard app.terminate() else { throw Scanner.Failure("Không thể tạm thoát Epson Scanner Monitor.") }
                defer { NSWorkspace.shared.openApplication(at:location,configuration:.init()) { _,error in
                    if let error { Task { @MainActor in self.error = error.localizedDescription } }
                } }
                for _ in 0..<30 where !app.isTerminated { try await Task.sleep(for:.milliseconds(100)) }
                try await Scanner.capture(to:file,dpi:resolution,rect:rect)
            } else {
                try await Scanner.capture(to:file,dpi:resolution,rect:rect)
            }
            if preview {
                self.board = try RasterIO.cgImage(RasterIO.read(file))
            } else {
                try await self.install(file)
                self.scanning = false
            }
        }
    }
}
