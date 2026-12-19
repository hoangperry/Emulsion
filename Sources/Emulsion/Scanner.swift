import Foundation
import ImageIO

enum Scanner {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    static func arguments(dpi: Int, rect: CGRect?) throws -> [String] {
        guard [75, 150, 1200, 2400, 3200].contains(dpi) else {
            throw Failure("Độ phân giải không được hỗ trợ.")
        }
        // A fresh epson2 process defaults to Positive Film. Some devices disable film-type.
        let base = ["-d", "epson2:", "--format=tiff", "--source", "TPU8x10",
                    "--mode", "Color", "--depth", "16", "--resolution", String(dpi),
                    "--color-correction","None","--film-type","Positive Film","--focus","64"]
        guard let rect else { return base }
        guard rect.origin.x >= 0, rect.origin.y >= 0,
              rect.size.width >= 0.1, rect.size.height >= 0.1,
              rect.maxX <= 203.21, rect.maxY <= 254.01 else {
            throw Failure("Vùng quét không hợp lệ. Hãy chọn lại trên ảnh xem trước.")
        }
        func mm(_ value: CGFloat) -> String {
            String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), Double(value))
        }
        return base + ["-l", mm(rect.minX), "-t", mm(rect.minY), "-x", mm(rect.width), "-y", mm(rect.height)]
    }

    static func capture(to url: URL, dpi: Int, rect: CGRect?) async throws {
        let options = try arguments(dpi: dpi, rect: rect)
        let manager = FileManager.default
        guard url.isFileURL, !manager.fileExists(atPath: url.path) else {
            throw Failure("Cần chọn đường dẫn tệp mới để lưu ảnh quét.")
        }
        guard let binary = ["/opt/homebrew/bin/scanimage", "/usr/local/bin/scanimage"]
            .first(where: manager.isExecutableFile(atPath:)) else {
            throw Failure("Không tìm thấy scanimage. Hãy cài bằng brew install sane-backends.")
        }

        let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? manager.removeItem(at: directory) }
        try "epson2\n".write(to: directory.appendingPathComponent("dll.conf"), atomically: true, encoding: .utf8)
        try "usb 0x04b8 0x012c\n".write(to: directory.appendingPathComponent("epson2.conf"), atomically: true, encoding: .utf8)
        let log = directory.appendingPathComponent("errors")
        try Data().write(to: log)
        let errors = try FileHandle(forWritingTo: log)
        defer { try? errors.close() }
        let output = directory.appendingPathComponent("scan.tiff")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = options + ["-o", output.path]
        process.standardError = errors
        process.environment = ["LC_ALL": "C", "SANE_CONFIG_DIR": directory.path]
        try await run(process, timeout: .seconds(dpi <= 150 ? 240 : 1800))
        guard process.terminationStatus == 0 else {
            let reason = (try? String(contentsOf: log, encoding: .utf8))?.suffix(400) ?? ""
            throw Failure("Không quét được. Kiểm tra nguồn, cáp USB và đóng ứng dụng khác đang dùng Epson. \(reason)")
        }
        guard let source = CGImageSourceCreateWithURL(output as CFURL, nil),
              let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              details[kCGImagePropertyDepth] as? Int == 16,
              details[kCGImagePropertyColorModel] as? String == kCGImagePropertyColorModelRGB as String else {
            throw Failure("Máy quét không trả về tệp TIFF màu RGB 16 bit hợp lệ.")
        }
        try Task.checkCancellation()
        try manager.moveItem(at: output, to: url)
    }

    static func run(_ process: Process, timeout: Duration) async throws {
        try Task.checkCancellation()
        do { try process.run() }
        catch { throw Failure("Không khởi chạy được scanimage. \(error.localizedDescription)") }
        let deadline = ContinuousClock.now + timeout
        do {
            while process.isRunning {
                guard ContinuousClock.now < deadline else {
                    throw Failure("Máy quét phản hồi quá lâu. Hãy kiểm tra kết nối USB.")
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            try Task.checkCancellation()
        } catch {
            if process.isRunning {
                process.terminate()
                await Task.detached {
                    let grace = ContinuousClock.now + .seconds(3)
                    while process.isRunning && ContinuousClock.now < grace {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                    process.waitUntilExit()
                }.value
            }
            throw error
        }
    }
}
