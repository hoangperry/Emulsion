import Foundation
import Testing

@testable import Emulsion

@Test func nativeExecutionRequired() throws {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let data = try Data(contentsOf: root.appendingPathComponent("Info.plist"))
  let keys = try #require(
    try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
  #expect(keys["LSRequiresNativeExecution"] as? Bool == true)
  #expect(Scanner.isNativeProcess)
  #expect(Scanner.supportsNative(URL(fileURLWithPath: "/usr/bin/arch")))
  #expect(!Scanner.supportsNative(root.appendingPathComponent("Info.plist")))
  #if arch(arm64)
    #expect(Scanner.nativeArchitecture == "arm64")
  #else
    #expect(Scanner.nativeArchitecture == "x86_64")
  #endif
  if let file = ProcessInfo.processInfo.environment["EMULSION_NATIVE_SCANNER"] {
    #expect(Scanner.supportsNative(URL(fileURLWithPath: file)))
  }
}

@Test func packagedScannerUsesOnlyTheBuiltInHelper() throws {
  let native = URL(fileURLWithPath: "/usr/bin/true")
  let external = ["/usr/bin/arch"]
  #expect(try Scanner.scannerBinary(bundled: native, external: external) == native.path)
  #expect(try Scanner.scannerBinary(bundled: nil, external: external) == external[0])
  #expect(throws: Scanner.Failure.self) {
    try Scanner.scannerBinary(bundled: nil, external: [])
  }
  for invalid in [URL(fileURLWithPath: #filePath), native.appendingPathComponent("missing")] {
    do {
      _ = try Scanner.scannerBinary(bundled: invalid, external: external)
      Issue.record("A packaged build must never fall back to an external scanner")
    } catch let error as Emulsion.Scanner.Failure {
      #expect(error.message.contains("Emulsion.dmg"))
      #expect(!error.message.contains("brew"))
    }
  }
}

@Test(arguments: [75, 150, 1200, 2400, 3200])
func scannerFullArea(dpi: Int) throws {
  let args = try Scanner.arguments(dpi: dpi, rect: nil)
  #expect(args.contains("TPU8x10"))
  #expect(args.contains("Color"))
  #expect(args.contains("16"))
  #expect(args.contains(String(dpi)))
  #expect(!args.contains("-x"))
  #expect(!args.contains("Negative Film"))
}

@Test func scannerCoordinatesInMillimeters() throws {
  let region = CGRect(x: 3.25, y: 13.125, width: 120, height: 30)
  let args = try Scanner.arguments(dpi: 2400, rect: region)
  #expect(
    Array(args.suffix(8)) == ["-l", "3.250", "-t", "13.125", "-x", "120.000", "-y", "30.000"])
}

@Test func scannerRejectsInvalidInput() {
  #expect(throws: Scanner.Failure.self) { try Scanner.arguments(dpi: 0, rect: nil) }
  for region in [CGRect.zero, .infinite, CGRect(x: -1, y: 0, width: 40, height: 20)] {
    #expect(throws: Scanner.Failure.self) { try Scanner.arguments(dpi: 150, rect: region) }
  }
}

@Test func scannerLimitsExecution() async throws {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/bin/sleep")
  process.arguments = ["10"]
  await #expect(throws: Scanner.Failure.self) {
    try await Scanner.run(process, timeout: .milliseconds(40))
  }
  #expect(!process.isRunning)
}

@Test(arguments: [50, 100, 150])
func scannerCancellationStopsChild(delay: Int) async throws {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/bin/sleep")
  process.arguments = ["10"]
  let task = Task { try await Scanner.run(process, timeout: .seconds(5)) }
  try await Task.sleep(for: .milliseconds(delay))
  let started = ContinuousClock.now
  task.cancel()
  await #expect(throws: CancellationError.self) { try await task.value }
  #expect(ContinuousClock.now - started < .seconds(6))
  #expect(!process.isRunning)
}

@Test func quickPreviewDoesNotReduceFinalDepth() throws {
  for dpi in [75, 150] {
    let args = try Scanner.arguments(dpi: dpi, rect: nil, preview: true)
    #expect(args.contains("--preview=yes"))
    #expect(args.contains("8"))
  }
  let area = CGRect(x: 1, y: 3, width: 45, height: 210)
  for dpi in [600, 1200, 2400, 3200] {
    let args = try Scanner.arguments(dpi: dpi, rect: area)
    #expect(!args.contains("--preview=yes"))
    #expect(args.contains("16"))
    #expect(args.contains(String(dpi)))
    #expect(throws: Scanner.Failure.self) {
      try Scanner.arguments(dpi: dpi, rect: area, preview: true)
    }
  }
}

@Test(arguments: [-2, -1, 0])
func adjustsScannerBrightnessOnlyForFullDepthTIFF(brightness: Int) throws {
  let rect = CGRect(x: 100.987, y: 22.755, width: 52.027, height: 231.245)
  let options = try Scanner.arguments(dpi: 1200, rect: rect, brightness: brightness)
  let preview = try Scanner.arguments(dpi: 75, rect: nil, preview: true, brightness: brightness)
  #expect(!preview.contains("--brightness"))
  #expect(options.contains("16"))
  if brightness == 0 {
    let defaults = try Scanner.arguments(dpi: 1200, rect: rect)
    #expect(options == defaults)
    #expect(!options.contains("--brightness"))
  } else {
    let index = try #require(options.firstIndex(of: "--brightness"))
    #expect(options[index + 1] == String(brightness))
    let geometry = try #require(options.firstIndex(of: "-l"))
    #expect(index < geometry)
  }
}

@Test(arguments: [-3, 1, Int.max])
func rejectsUnknownTIFFBrightness(value: Int) {
  #expect(throws: Scanner.Failure.self) {
    try Scanner.arguments(dpi: 1200, rect: nil, brightness: value)
  }
}
