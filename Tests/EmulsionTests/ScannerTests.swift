import Foundation
import Testing
@testable import Emulsion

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
    #expect(Array(args.suffix(8)) == ["-l", "3.250", "-t", "13.125", "-x", "120.000", "-y", "30.000"])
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

@Test func scannerCancellationStopsChild() async throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sleep")
    process.arguments = ["10"]
    let task = Task { try await Scanner.run(process, timeout: .seconds(5)) }
    try await Task.sleep(for: .milliseconds(100))
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(!process.isRunning)
}
