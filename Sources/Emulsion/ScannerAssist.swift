import IOKit
import SwiftUI

enum ScannerDiagnostic: Equatable, Sendable {
  case helperUnavailable(String)
  case usbUnknown, missing, busy, denied, unavailable
  case failed(String)
  case ready(infrared: Bool)

  // Query only the GT-X900 service. A failed registry query is not proof of absence.
  private static func connectedUSB() -> Bool? {
    let query: [String: Any] = [
      kIOProviderClassKey: "IOUSBHostDevice",
      kIOPropertyMatchKey: ["idVendor": Scanner.vendorID, "idProduct": Scanner.productID],
    ]
    var iterator: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(kIOMainPortDefault, query as CFDictionary, &iterator)
        == KERN_SUCCESS
    else { return nil }
    defer { IOObjectRelease(iterator) }
    let scanner = IOIteratorNext(iterator)
    guard scanner != 0 else { return IOIteratorIsValid(iterator) != 0 ? false : nil }
    IOObjectRelease(scanner)
    return true
  }

  static func check(
    _ mount: ScanMount, helper: @Sendable () throws -> String = { try Scanner.scannerBinary() },
    connected: @Sendable () -> Bool? = connectedUSB,
    probe: @Sendable (String, ScanMount) async throws -> Scanner.DriverReport = {
      try await Scanner.driverReport($0, mount: $1)
    }
  ) async throws -> Self {
    try Task.checkCancellation()
    guard Scanner.isNativeProcess else {
      return .helperUnavailable(tr("Mở Emulsion ở chế độ gốc.", "Run Emulsion natively."))
    }
    let binary: String
    do { binary = try helper() } catch { return .helperUnavailable(error.localizedDescription) }
    guard let present = connected() else { return .usbUnknown }
    guard present else { return .missing }
    do {
      try Task.checkCancellation()
      let report = try await probe(binary, mount)
      try Task.checkCancellation()
      return classify(report, mount: mount)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      return .failed(error.localizedDescription)
    }
  }

  private static func classify(_ report: Scanner.DriverReport, mount: ScanMount) -> Self {
    guard report.status == 0 else {
      let message = report.errors.lowercased()
      if message.contains("device busy") || message.contains("resource busy") { return .busy }
      let denied = message.contains("access to resource has been denied")
      if denied || message.contains("access denied") { return .denied }
      return .unavailable
    }
    let options = report.options + "\n" + report.errors
    let selected = options.split(whereSeparator: \.isNewline).contains {
      $0.split(whereSeparator: \.isWhitespace).first == "--source"
        && $0.contains("[\(mount.source)]") && !$0.contains("[inactive]")
    }
    guard selected, Scanner.hasMode("Color", in: options) else { return .unavailable }
    return .ready(infrared: mount != .glass && Scanner.hasInfrared(options))
  }

  var foundHelper: Bool {
    if case .helperUnavailable = self { return false }
    return true
  }

  var title: String {
    switch self {
    case .helperUnavailable: tr("Thiếu trình quét tương thích", "Compatible helper unavailable")
    case .usbUnknown: tr("Chưa xác minh được USB", "USB status unknown")
    case .missing: tr("Không thấy V700 qua USB", "V700 not found on USB")
    case .busy: tr("V700 đang bận", "V700 is busy")
    case .denied: tr("Không có quyền truy cập USB", "USB access denied")
    case .unavailable:
      tr("Đã kết nối USB, chưa dùng được nguồn quét", "USB connected, source unavailable")
    case .failed: tr("Đã kết nối USB, kiểm tra bị gián đoạn", "USB connected, check interrupted")
    case .ready: tr("V700 phản hồi qua USB", "V700 responded over USB")
    }
  }

  var hint: String {
    switch self {
    case .failed(let message), .helperUnavailable(let message): message
    case .usbUnknown:
      tr(
        "Hãy cắm lại cáp và kiểm tra USB trong Thông tin hệ thống.",
        "Reconnect the cable and check USB in System Information.")
    case .missing:
      tr(
        "Bật máy quét, cắm cáp trực tiếp vào máy Mac rồi thử lại.",
        "Power on the scanner, connect it directly to your Mac and retry.")
    case .denied:
      tr(
        "Mở khóa máy Mac, cắm lại cáp và cho phép kết nối phụ kiện nếu được hỏi.",
        "Unlock your Mac, reconnect the cable and allow the accessory if prompted.")
    case .busy:
      tr(
        "Đợi lượt quét kết thúc. Thoát Epson Scan 2 và các ứng dụng quét khác rồi thử lại.",
        "Wait for the scan to finish. Quit Epson Scan 2 and other scanning apps, then retry.")
    case .unavailable:
      tr(
        "Đóng ứng dụng có thể đang dùng máy quét. Kiểm tra cáp nắp đèn và nguồn quét đã chọn.",
        "Close apps that may be using the scanner. Check the lid cable and selected source.")
    case .ready(true):
      tr(
        "Driver có chế độ RGB và IR. Hãy quét xem trước để kiểm tra hình ảnh.",
        "The driver lists RGB and IR. Run a preview to check the image.")
    case .ready(false):
      tr(
        "Có RGB. IR cần khay hoặc ANR nâng và driver hỗ trợ.",
        "RGB is available. IR requires a holder or raised ANR and driver support.")
    }
  }
}

struct ScannerAssistButton: View {
  let studio: Studio
  @State private var showing = false

  var body: some View {
    let label = tr("Chẩn đoán máy quét", "Scanner Diagnostics")
    Button(label, systemImage: "stethoscope") { showing = true }
      .labelStyle(.iconOnly).help(label).accessibilityLabel(label)
      .disabled(studio.job != nil)
      .sheet(isPresented: $showing) { ScannerDiagnosticPanel(studio: studio) }
  }
}

struct ScannerDiagnosticPanel: View {
  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var result: ScannerDiagnostic?
  @State private var task: Task<Void, Never>?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label(tr("Chẩn đoán máy quét", "Scanner Diagnostics"), systemImage: "stethoscope")
        .font(.title3.bold())
      Text("GT-X900 / V700  ·  \(studio.mount.source)  ·  \(Scanner.nativeArchitecture)")
        .font(.caption.monospaced()).foregroundStyle(.secondary)
      Divider()
      if let result {
        VStack(alignment: .leading, spacing: 5) {
          Text(result.title).font(.headline)
          Text(result.hint)
          if result.foundHelper {
            Text(tr("Đã tìm thấy trình quét gốc.", "Native scanner helper found."))
              .font(.caption).foregroundStyle(.secondary)
          }
        }.accessibilityElement(children: .combine)
      } else if task != nil {
        ProgressView(tr("Đang kiểm tra…", "Checking…")).controlSize(.small)
      } else {
        Text(
          tr(
            "Kiểm tra trình quét, cáp USB và chế độ driver. Không quét ảnh hay đóng ứng dụng.",
            "Check the helper, USB connection and driver modes. No image is scanned and no app is closed."
          ))
      }
      if studio.monitor != nil {
        Text(
          tr(
            "Epson Scanner Monitor đang chạy. Nếu máy bận, hãy thoát Monitor hoặc chọn tùy chọn thoát khi quét.",
            "Epson Scanner Monitor is running. If the scanner is busy, quit Monitor "
              + "or select the option to quit it when scanning."
          )
        )
        .font(.callout).foregroundStyle(.secondary)
      }
      HStack {
        Spacer()
        if let task {
          Button(tr("Hủy", "Cancel")) { task.cancel() }.keyboardShortcut(.cancelAction)
        } else {
          Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
          Button(result == nil ? tr("Kiểm tra USB", "Check USB") : tr("Thử lại", "Retry")) {
            runCheck()
          }.keyboardShortcut(.defaultAction).disabled(studio.job != nil)
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(20).frame(width: 420)
    .interactiveDismissDisabled(task != nil)
    .onDisappear { task?.cancel() }
  }

  private func runCheck() {
    guard task == nil, studio.job == nil else { return }
    result = nil
    let mount = studio.mount
    task = Task {
      defer { task = nil }
      do {
        result = try await ScannerDiagnostic.check(mount)
      } catch is CancellationError {
        result = nil
      } catch {
        result = .failed(error.localizedDescription)
      }
    }
  }
}
