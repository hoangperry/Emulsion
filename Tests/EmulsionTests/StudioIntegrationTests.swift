import Foundation
import Testing

@testable import Emulsion

struct StudioIntegrationTests {
  @Test func identifiersRespectFilmOrderAndSuffix() throws {
    let label = FilmLabel(first: 4, reversed: true, firstA: true, format: .full, dxCode: "96-15")
    #expect(label.exportName(at: 0, count: 3) == "06A")
    #expect(label.exportName(at: 2, count: 3) == "04A")
    #expect(FilmLabel(dxCode: "2/../").isValid == false)
    let half = FilmLabel(first: 4, firstA: true, format: .half)
    #expect((0..<4).map { half.exportName(at: $0, count: 4) } == ["04A", "05", "05A", "06"])
    #expect(FilmLabel(first: 0, descending: true, format: .half).number(at: 1) == -1)
  }

  @Test @MainActor func cameraInputIsExplicitAndRestoresAsNegative() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString + ".jpg")
    defer { try? FileManager.default.removeItem(at: file) }
    let photo = Raster(width: 96, height: 64, pixels: Array(repeating: 34567, count: 96 * 64 * 3))
    try RasterIO.write(photo, to: file)
    let studio = Studio()
    try await studio.install(file)
    #expect(!studio.adjust.negative)
    try await studio.install(file, cameraNegative: true, allowEdgeReading: false)
    #expect(studio.adjust.negative && studio.cameraNegative)
    #expect(!studio.readingEdges)
    let entry = try await LibraryStrip(studio)
    try await studio.install(file, restoring: entry)
    #expect(studio.cameraNegative && !studio.allowEdgeReading)
    #expect(studio.adjust.negative)
    #expect(throws: (any Error).self) { try CameraImport.readRaw(file) }
  }

  @Test func infraredRequiresAnAdvertisedModeAndSeparateChannel() throws {
    #expect(Scanner.hasInfrared("  --mode Lineart|Gray|Color|Infrared [Color]\n"))
    #expect(!Scanner.hasInfrared("--mode Lineart|Gray|Color [Color]\n --filter Infrared"))
    #expect(!Scanner.hasInfrared("--mode Color|InfraredFake"))
    #expect(!Scanner.hasInfrared("--mode Color|Infrared [inactive]"))
    #expect(
      Scanner.probeArguments(.holder) == ["-d", "epson2:", "--source", "Transparency Unit", "-A"])
    let rect = CGRect(x: 4, y: 5, width: 15, height: 20)
    let args = try Scanner.arguments(dpi: 2400, rect: rect, mount: .anr, infrared: true)
    #expect(args.contains("Infrared") && !args.contains("Color"))
    #expect(!args.contains("--color-correction"))
    let brightness = try #require(args.firstIndex(of: "--brightness"))
    #expect(args[brightness + 1] == "-2")
    #expect(args.contains("Transparency Unit"))
    #expect(throws: Scanner.Failure.self) {
      try Scanner.arguments(dpi: 2400, rect: rect, mount: .glass, infrared: true)
    }
    #expect(throws: Scanner.Failure.self) {
      try Scanner.arguments(dpi: 75, rect: nil, preview: true, infrared: true)
    }
  }

  @Test func pairedSettingsHaveDistinctBrightnessAndRespectTheDriver() {
    #expect(ScanPair.alternate(0) == -1)
    #expect(ScanPair.alternate(-1) == 0)
    #expect(ScanPair.alternate(-2) == 0)
  }

  @Test func captureStepsKeepSeparateOriginalsAndIndependentIR() throws {
    let folder = FileManager.default.temporaryDirectory
    let job = ScanPair(folder: folder, mode: .combined, fullBorder: true)
    let steps = job.steps(brightness: -1)
    #expect(steps.map(\.brightness) == [-1, 0, 0])
    #expect(steps.map(\.infrared) == [false, false, true])
    let channel = try #require(job.infrared)
    #expect(steps.map(\.url) == [job.first, job.second, channel])
    #expect(Set(steps.map(\.url)).count == 3)
    #expect(channel.lastPathComponent.hasSuffix("-IR.tif"))
    #expect(job.fullBorder)
    let single = ScanPair(folder: folder, mode: .infrared)
    #expect(single.steps(brightness: -2).map(\.infrared) == [false, true])
    #expect(single.steps(brightness: -2).map(\.brightness) == [-2, 0])
    let rgb = ScanPair(folder: folder, mode: .merge)
    #expect(rgb.steps(brightness: 0).map(\.brightness) == [0, -1])
    #expect(rgb.steps(brightness: 0).allSatisfy { !$0.infrared })
  }

  @Test func loupeAccountsForLetterboxingAndEdges() {
    let size = CGSize(width: 400, height: 200)
    let canvas = CGSize(width: 500, height: 500)
    #expect(LoupeGeometry.point(CGPoint(x: 75, y: 50), size: size, in: canvas) == nil)
    #expect(
      LoupeGeometry.point(CGPoint(x: 250, y: 250), size: size, in: canvas)
        == CGPoint(x: 0.5, y: 0.5))
    #expect(LoupeGeometry.point(.zero, size: .zero, in: canvas) == nil)
  }
}
