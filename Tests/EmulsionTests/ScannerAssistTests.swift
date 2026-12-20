import SwiftUI
import Testing

@testable import Emulsion

struct ScannerAssistTests {
  private let options = """
    All options specific to device `epson2:':
        --mode Lineart|Gray|Color|Infrared [Color]
        --source Flatbed|Transparency Unit|TPU8x10 [Transparency Unit]
    """

  @Test func onlyMatchingUSBAndNativeHelperAllowAnOptionsProbe() async throws {
    for connected in [false, nil] as [Bool?] {
      let result = try await ScannerDiagnostic.check(
        .anr, helper: { "/native" }, connected: { connected },
        probe: { _, _ in
          Issue.record("No scanner should be opened.")
          throw CancellationError()
        })
      #expect(result == (connected == nil ? .usbUnknown : .missing))
    }
    let missing = try await ScannerDiagnostic.check(
      .glass, helper: { throw Emulsion.Scanner.Failure("helper") },
      connected: {
        Issue.record("No hardware check without a helper.")
        return true
      },
      probe: { _, _ in throw CancellationError() })
    #expect(missing == .helperUnavailable("helper"))
    #expect(!missing.foundHelper)
  }

  @Test func realProcessUsesOnlyTheDiagnosticArguments() async throws {
    let report = try await Emulsion.Scanner.driverReport("/bin/echo", mount: .anr)
    #expect(report.status == 0)
    #expect(report.options == "-d epson2: --source Transparency Unit -A\n")
    #expect(report.errors.isEmpty)
  }

  @Test func diagnosableDriverFailuresRemainDistinctWithoutEchoingDebugLogs() async throws {
    let cases: [(String, ScannerDiagnostic)] = [
      ("scanimage: open of device epson2: failed: Device busy", .busy),
      ("sanei_usb_open: libusb complained: Resource busy\nInvalid argument", .busy),
      ("Access to resource has been denied", .denied),
      ("Access denied (insufficient permissions)", .denied),
      ("open of device epson2: failed: Invalid argument", .unavailable),
    ]
    for (message, expected) in cases {
      let result = try await ScannerDiagnostic.check(
        .holder, helper: { "/native" }, connected: { true },
        probe: { _, _ in .init(status: 1, options: options, errors: message + " PRIVATE") })
      #expect(result == expected)
      #expect(!result.hint.contains("PRIVATE"))
      #expect(!result.title.isEmpty && result.foundHelper)
    }
  }

  @Test func checksSourceAndActiveModesWithoutAcquiring() async throws {
    func verify(_ mount: ScanMount, _ text: String, _ expected: ScannerDiagnostic) async throws {
      let result = try await ScannerDiagnostic.check(
        mount, helper: { "/native" }, connected: { true },
        probe: { path, source in
          #expect(path == "/native" && mount == source)
          #expect(
            Emulsion.Scanner.probeArguments(source) == [
              "-d", "epson2:", "--source", mount.source, "-A",
            ])
          return .init(status: 0, options: text, errors: "")
        })
      #expect(result == expected)
      #expect(!result.hint.isEmpty)
    }
    let noIR = options.replacingOccurrences(of: "|Infrared", with: "")
    let glass = options.replacingOccurrences(of: "[Transparency Unit]", with: "[TPU8x10]")
    let inactive = options.replacingOccurrences(of: "[Color]", with: "[inactive]")
    try await verify(.anr, options, .ready(infrared: true))
    try await verify(.anr, noIR, .ready(infrared: false))
    try await verify(.glass, options, .unavailable)
    try await verify(.glass, glass, .ready(infrared: false))
    try await verify(.anr, "", .unavailable)
    try await verify(.anr, inactive, .unavailable)
  }

  @Test func cancellationStopsCheckAndTimeoutCanBeRetried() async throws {
    await #expect(throws: CancellationError.self) {
      try await ScannerDiagnostic.check(
        .anr, helper: { "/native" }, connected: { true },
        probe: { _, _ in throw CancellationError() })
    }
    let failed = try await ScannerDiagnostic.check(
      .anr, helper: { "/native" }, connected: { true },
      probe: { _, _ in throw Emulsion.Scanner.Failure("timeout") })
    #expect(failed == .failed("timeout"))
  }

  private func fixture(clipping: Bool, dust: Bool, neutral: Bool = false) -> Strip {
    var rgb = [UInt16]()
    for y in 0..<120 {
      for x in 0..<180 {
        let rail = y < 17 || y >= 103
        let spot = dust && y == 50 && [40, 64, 88, 112, 136].contains(x)
        let level: UInt16 = rail ? .max : spot ? 1000 : UInt16(28000 + x * 10)
        let red = clipping && (56...62).contains(x) ? UInt16.max : level
        let blue = neutral || rail || spot ? level : level - 5000
        rgb += [red, level, blue]
      }
    }
    let frame = Frame(rect: CGRect(x: 0, y: 0, width: 180, height: 120))
    return Strip(image: Raster(width: 180, height: 120, pixels: rgb), frames: [frame])
  }

  @Test func onlyInteriorEvidenceGuidesPassesAcrossOrientations() throws {
    for (clipping, dust, expected) in [
      (false, false, nil), (true, false, PassMode.merge), (false, true, .infrared),
      (true, true, .combined),
    ] {
      let strip = fixture(clipping: clipping, dust: dust)
      let edit = Adjust(turns: 1, mirrored: true, negative: false)
      let frame = strip.frames[0]
      let checked = try QualityCheck.inspect(strip, frame: frame, edit: edit, preview: true)
      #expect(checked.summary.clipping)
      let advice = try #require(
        try ScannerPassAdvice.measure(strip, frame: frame, edit: edit, quality: checked))
      #expect(advice.mode(for: .holder) == expected)
      #expect(advice.mode(for: .anr) == expected)
      #expect(advice.mode(for: .glass) == (clipping ? .merge : nil))
      #expect(advice.spots == (dust ? 5 : 0))
      #expect(!advice.headline(.anr).isEmpty)
      #expect(advice.reason(.anr).contains("RGB"))
      #expect(advice.reason(.glass).contains("IR") == dust)
    }
  }

  @Test func skipIRForMonochromeEditsAndNeutralScans() throws {
    for monochrome in [true, false] {
      let strip = fixture(clipping: false, dust: true, neutral: !monochrome)
      let edit = Adjust(negative: false, monochrome: monochrome)
      let frame = strip.frames[0]
      let checked = try QualityCheck.inspect(strip, frame: frame, edit: edit, preview: true)
      let advice = try #require(
        try ScannerPassAdvice.measure(strip, frame: frame, edit: edit, quality: checked))
      #expect(advice.spots >= 3)
      #expect(advice.mode(for: .holder) == nil)
      #expect(advice.reason(.holder).contains("IR"))
    }
  }

  @Test func noExtraRGBForClippingFromEditsOrPartialFrames() throws {
    let strip = fixture(clipping: false, dust: false)
    let frame = strip.frames[0]
    let edit = Adjust(negative: false, whitePoint: 2000)
    let checked = try QualityCheck.inspect(strip, frame: frame, edit: edit, preview: true)
    #expect(checked.summary.clippedHigh == checked.summary.count)
    let advice = try #require(
      try ScannerPassAdvice.measure(strip, frame: frame, edit: edit, quality: checked))
    #expect(advice.mode(for: .anr) == nil)
    let partial = Frame(rect: frame.rect, partial: true)
    #expect(
      try ScannerPassAdvice.measure(strip, frame: partial, edit: edit, quality: checked) == nil)
  }

  @Test @MainActor func renderingDiagnosticsKeepsScannerIdleAndConsentUnchanged() {
    _ = NSApplication.shared
    let studio = Studio()
    studio.releaseMonitor = true
    let host = NSHostingView(rootView: ScannerDiagnosticPanel(studio: studio))
    #expect(host.fittingSize.width == 420 && host.fittingSize.height < 450)
    #expect(studio.job == nil && studio.releaseMonitor)
    let advice = ScannerPassAdvice(samples: 100, clipped: 2, spots: 9, monochrome: false)
    let hint = NSHostingView(
      rootView: ScannerPassReadout(advice: advice, mount: .anr).frame(width: 225))
    #expect(hint.fittingSize.height > 60 && hint.fittingSize.height < 400)
  }
}
