import Foundation
import ImageIO

enum Scanner {
  #if arch(arm64)
    static let nativeArchitecture = "arm64"
    private static let cpu = CPU_TYPE_ARM64
  #else
    static let nativeArchitecture = "x86_64"
    private static let cpu = CPU_TYPE_X86_64
  #endif

  static var isNativeProcess: Bool {
    #if arch(arm64)
      return true
    #else
      var translated: Int32 = 0
      var size = MemoryLayout<Int32>.size
      let result = sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0)
      return result == 0 ? translated == 0 : errno == ENOENT
    #endif
  }

  static func supportsNative(_ url: URL) -> Bool {
    let file = url.resolvingSymlinksInPath()
    let architectures = CFBundleCopyExecutableArchitecturesForURL(file as CFURL) as? [NSNumber]
    return architectures?.contains(NSNumber(value: cpu)) == true
  }

  struct Failure: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ message: String) { self.message = message }
  }

  static func arguments(
    dpi: Int, rect: CGRect?, preview: Bool = false, brightness: Int = 0, mount: ScanMount = .glass,
    focus: Int? = nil, infrared: Bool = false
  ) throws -> [String] {
    guard !infrared || (!preview && rect != nil && brightness == 0 && mount != .glass) else {
      throw Failure(tr("Vùng IR không hợp lệ.", "Invalid infrared scan settings."))
    }
    let position = focus ?? mount.focus
    guard (0...254).contains(position) else {
      throw Failure(tr("Mức lấy nét phải từ 0 đến 254.", "Focus must be between 0 and 254."))
    }
    guard (-2...0).contains(brightness) else {
      throw Failure(tr("Độ sáng máy quét không hợp lệ.", "Invalid scanner brightness."))
    }
    guard [75, 150, 600, 1200, 2400, 3200].contains(dpi), !preview || dpi <= 150 else {
      throw Failure(tr("Độ phân giải không được hỗ trợ.", "Unsupported resolution."))
    }
    // A fresh epson2 process defaults to Positive Film. Some devices disable film-type.
    let base =
      [
        "-d", "epson2:", "--format=tiff", "--source", mount.source,
        "--mode", infrared ? "Infrared" : "Color", "--depth", preview ? "8" : "16", "--resolution",
        String(dpi),
      ] + (infrared ? [] : ["--color-correction", "None"])
      + ["--film-type", "Positive Film", "--focus", String(position)]
      + (preview ? ["--preview=yes"] : [])
      + levelOptions(brightness, preview: preview, infrared: infrared)
    guard let rect else { return base }
    guard mount.contains(rect) else {
      throw Failure(
        tr(
          "Vùng quét không hợp lệ. Hãy chọn lại trên ảnh xem trước.",
          "Invalid scan area. Select a new area in the preview."))
    }
    func mm(_ value: CGFloat) -> String {
      String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), Double(value))
    }
    return base + [
      "-l", mm(rect.minX), "-t", mm(rect.minY), "-x", mm(rect.width), "-y", mm(rect.height),
    ]
  }

  private static func levelOptions(_ brightness: Int, preview: Bool, infrared: Bool) -> [String] {
    // The GT-X900 clips most of the IR background at its default level.
    if infrared { return ["--brightness", "-2"] }
    return preview || brightness == 0 ? [] : ["--brightness", String(brightness)]
  }

  static func capture(
    to url: URL, dpi: Int, rect: CGRect?, preview: Bool = false, brightness: Int = 0,
    mount: ScanMount = .glass, focus: Int? = nil, infrared: Bool = false, probe: Bool = false
  ) async throws {
    guard isNativeProcess else {
      throw Failure(
        tr("Cần chạy Emulsion trực tiếp trên chip của máy.", "Run Emulsion natively on this Mac."))
    }
    let options = try arguments(
      dpi: dpi, rect: rect, preview: preview, brightness: brightness, mount: mount, focus: focus,
      infrared: infrared)
    try await execute(
      options, to: url, dpi: dpi, mode: (preview, infrared), probe: probe ? mount : nil)
  }
}

extension Scanner {
  static let bundledScanner: URL? = {
    let bundle = Bundle.main
    let helper = bundle.bundleURL.appendingPathComponent("Contents/Helpers/scanimage")
    let packaged = bundle.object(forInfoDictionaryKey: "EmulsionBundledScanner") as? Bool == true
    return packaged || FileManager.default.fileExists(atPath: helper.path) ? helper : nil
  }()

  static func scannerBinary(
    bundled: URL? = bundledScanner,
    external: [String] = ["/opt/homebrew/bin/scanimage", "/usr/local/bin/scanimage"]
  ) throws -> String {
    func usable(_ file: URL) -> Bool {
      FileManager.default.isExecutableFile(atPath: file.path) && supportsNative(file)
    }

    if let bundled {
      guard usable(bundled) else {
        throw Failure(
          tr(
            "Thiếu hoặc lỗi bộ quét tích hợp. Tải lại Emulsion.dmg và thay Emulsion trong Applications.",
            "Scanner helper unavailable. Download Emulsion.dmg again and replace Emulsion in Applications."
          ))
      }
      return bundled.path
    }

    guard let binary = external.first(where: { usable(URL(fileURLWithPath: $0)) }) else {
      throw Failure(
        tr(
          "Để quét qua USB, hãy cài Emulsion từ Emulsion.dmg. Bạn vẫn có thể mở ảnh từ máy.",
          "For USB scanning, install Emulsion from Emulsion.dmg. You can still open image files."
        ))
    }
    return binary
  }

  static func probeArguments(_ mount: ScanMount) -> [String] {
    ["-d", "epson2:", "--source", mount.source, "-A"]
  }

  static let vendorID = 0x04b8
  static let productID = 0x012c

  struct DriverReport: Sendable {
    let status: Int32
    let options: String
    let errors: String
  }

  private static func driver(
    _ binary: String, in directory: URL, arguments: [String]
  ) throws -> Process {
    try "epson2\n".write(
      to: directory.appendingPathComponent("dll.conf"), atomically: true, encoding: .utf8)
    try String(format: "usb 0x%04x 0x%04x\n", vendorID, productID).write(
      to: directory.appendingPathComponent("epson2.conf"), atomically: true, encoding: .utf8)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
    process.arguments = ["-" + nativeArchitecture, binary] + arguments
    process.environment = ["LC_ALL": "C", "SANE_CONFIG_DIR": directory.path]
    return process
  }

  static func driverReport(_ binary: String, mount: ScanMount, diagnostic: Bool = true)
    async throws -> DriverReport
  {
    let manager = FileManager.default
    let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? manager.removeItem(at: directory) }
    let process = try driver(binary, in: directory, arguments: probeArguments(mount))
    // epson2 can turn libusb's busy/denied into "Invalid argument". Keep the
    // cause for diagnostics only, and never display or retain the USB log.
    if diagnostic { process.environment?["SANE_DEBUG_SANEI_USB"] = "1" }
    let report = directory.appendingPathComponent("capabilities")
    let log = directory.appendingPathComponent("errors")
    try Data().write(to: report)
    try Data().write(to: log)
    let output = try FileHandle(forWritingTo: report)
    defer { try? output.close() }
    let errors = try FileHandle(forWritingTo: log)
    defer { try? errors.close() }
    process.standardOutput = output
    process.standardError = errors
    try await run(process, timeout: .seconds(diagnostic ? 20 : 90))
    return try DriverReport(
      status: process.terminationStatus, options: String(contentsOf: report, encoding: .utf8),
      errors: String(contentsOf: log, encoding: .utf8))
  }

  private static func execute(
    _ options: [String], to url: URL, dpi: Int, mode: (preview: Bool, infrared: Bool),
    probe: ScanMount?
  ) async throws {
    let manager = FileManager.default
    guard url.isFileURL, !manager.fileExists(atPath: url.path) else {
      throw Failure(tr("Chọn tên tệp mới để lưu ảnh quét.", "Choose a new filename for the scan."))
    }
    let binary = try scannerBinary()
    if let mount = probe {
      let report = try await driverReport(binary, mount: mount, diagnostic: false)
      guard report.status == 0 else { throw scanFailed(report.errors) }
      guard hasInfrared(report.options + "\n" + report.errors) else {
        throw Failure(
          tr(
            "Driver không báo chế độ Infrared. Hãy nhập kênh IR từ tệp TIFF.",
            "This driver does not list Infrared. Import a registered IR TIFF instead."))
      }
      return
    }
    let directory = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try manager.createDirectory(
      at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? manager.removeItem(at: directory) }
    let log = directory.appendingPathComponent("errors")
    try Data().write(to: log)
    let errors = try FileHandle(forWritingTo: log)
    defer { try? errors.close() }
    let output = directory.appendingPathComponent("scan.tiff")
    let process = try driver(binary, in: directory, arguments: options + ["-o", output.path])
    process.standardError = errors
    try await run(process, timeout: .seconds(dpi <= 150 ? 240 : 1800))
    try validateOutput(
      output, log: log, status: process.terminationStatus, preview: mode.preview,
      infrared: mode.infrared)
    try Task.checkCancellation()
    try manager.moveItem(at: output, to: url)
  }

  static func hasInfrared(_ options: String) -> Bool {
    hasMode("Infrared", in: options)
  }

  static func hasMode(_ mode: Substring, in options: String) -> Bool {
    options.split(whereSeparator: \.isNewline).contains { line in
      let words = line.split(whereSeparator: \.isWhitespace)
      return words.count > 1 && words[0] == "--mode" && !words.contains("[inactive]")
        && words[1].split(separator: "|").contains(mode)
    }
  }

  private static func scanFailed(_ reason: String) -> Failure {
    Failure(
      tr(
        "Không quét được. Kiểm tra nguồn, cáp USB và đóng ứng dụng khác đang dùng Epson.",
        "Scan failed. Check the power and USB cable, then close other apps using the scanner.")
        + " \(reason.suffix(400))")
  }

  private static func validateOutput(
    _ output: URL, log: URL, status: Int32, preview: Bool, infrared: Bool
  ) throws {
    guard status == 0 else {
      throw scanFailed((try? String(contentsOf: log, encoding: .utf8)) ?? "")
    }
    if infrared {
      guard PassProcessor.compatible(output, infrared: true) else {
        throw Failure(
          tr("Lượt IR không trả về ảnh xám hợp lệ.", "Infrared did not return a grayscale TIFF."))
      }
      return
    }
    guard let source = CGImageSourceCreateWithURL(output as CFURL, nil),
      let details = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      details[kCGImagePropertyDepth] as? Int == (preview ? 8 : 16),
      details[kCGImagePropertyColorModel] as? String == kCGImagePropertyColorModelRGB as String
    else {
      if preview { throw Failure(tr("Ảnh xem trước không hợp lệ.", "Invalid preview.")) }
      throw Failure(
        tr(
          "Máy quét không trả về tệp TIFF màu RGB 16 bit hợp lệ.",
          "The scanner did not return a valid 16-bit RGB TIFF."))
    }
  }

  static func run(_ process: Process, timeout: Duration) async throws {
    try Task.checkCancellation()
    do { try process.run() } catch {
      throw Failure(
        tr("Không khởi chạy được scanimage.", "Could not start scanimage.")
          + " \(error.localizedDescription)")
    }
    let deadline = ContinuousClock.now + timeout
    do {
      while process.isRunning {
        guard ContinuousClock.now < deadline else {
          throw Failure(
            tr(
              "Máy quét phản hồi quá lâu. Hãy kiểm tra kết nối USB.",
              "The scanner timed out. Check the USB connection."))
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
          // waitUntilExit can block a cooperative worker after Foundation has
          // already observed the child exit. Keep the forced-stop wait bounded too.
          guard process.isRunning else { return }
          kill(process.processIdentifier, SIGKILL)
          let deadline = ContinuousClock.now + .seconds(2)
          while process.isRunning && ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
          }
        }.value
      }
      throw error
    }
  }
}
