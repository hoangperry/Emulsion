import SwiftUI
import Testing

@testable import Emulsion

struct ProofArchiveTests {
  private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
  private var archive: ProofArchive { ProofArchive(folder: folder) }

  private func sample(_ first: Int = 39, edges: Bool = false) throws -> ProofRoll {
    let photo = Raster(width: 80, height: 60, pixels: (0..<14_400).map { UInt16($0 + 1000) })
    let frame = Frame(rect: CGRect(x: 4, y: 3, width: 72, height: 50), partial: true)
    var strip = Strip(image: photo, frames: [frame])
    strip.singleBorder = CGRect(x: 0, y: 0, width: 80, height: 60)
    let edit = Adjust(filmBase: FilmBase(red: 50000, green: 32000, blue: 22000))
    let sheet = try ContactSheet(
      strip: strip, frames: [frame], edits: [edit], indices: [0], negative: true,
      style: .filmstrip, scannedEdges: edges, fullRoll: true)
    let label = FilmLabel(
      stock: "Gold", first: first, descending: true, firstA: true, dxCode: "96-1")
    return try ProofRoll().adding(sheet, label: label, name: "A.tif", title: "Dải A")
  }

  @Test(arguments: [true, false]) func relaunchRestoresExactSheet(edges: Bool) throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(try archive.read() == nil)
    let one = try sample(edges: edges)
    let first = try #require(one.entries.first)
    let two = try one.adding(
      first.proof, label: FilmLabel(first: 4, firstA: true), name: "B.tif", title: "Dải B")
    try archive.write(two, title: "Đà Lạt", replacing: ProofRoll())
    let saved = try #require(try archive.read())
    #expect(saved.title == "Đà Lạt")
    #expect(saved.roll.label == two.label)
    #expect(saved.roll.entries.map(\.id) == two.entries.map(\.id))
    #expect(saved.roll.entries.map(\.numbers) == [[39], [4]])
    #expect(saved.roll.entries.map(\.title) == ["Dải A", "Dải B"])
    #expect(saved.roll.entries.map(\.name) == ["A.tif", "B.tif"])
    #expect(saved.roll.entries.first?.proof.base == first.proof.base)
    #expect(saved.roll.entries.first?.proof.scannedEdges == edges)
    let before = try two.sheet().render(title: saved.title, label: two.label)
    let after = try saved.roll.sheet().render(title: saved.title, label: saved.roll.label)
    let original = try #require(before.dataProvider?.data)
    let restored = try #require(after.dataProvider?.data)
    #expect(original as Data == restored as Data)
    let perm = try FileManager.default.attributesOfItem(atPath: archive.file.path)
    #expect(perm[.posixPermissions] as? Int == 0o600)
    let remainder = saved.roll.removing(first.id)
    try archive.write(remainder, title: "Đã sửa", replacing: saved.roll)
    #expect(try archive.read()?.roll.entries.map(\.numbers) == [[4]])
    #expect(try archive.read()?.title == "Đã sửa")
    #expect(throws: (any Error).self) {
      try archive.write(ProofRoll(), title: "", replacing: saved.roll)
    }
    try archive.write(ProofRoll(), title: "", replacing: remainder)
    #expect(!archive.exists)
    #expect(try archive.read() == nil)
  }

  @Test func rejectsDamagedRollAndPreservesLastGoodWrite() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let roll = try sample()
    try archive.write(roll, title: "A", replacing: ProofRoll())
    let good = try Data(contentsOf: archive.file)
    #expect(throws: (any Error).self) {
      try archive.write(roll, title: String(repeating: "X", count: 150), replacing: roll)
    }
    #expect(try Data(contentsOf: archive.file) == good)
    #expect(throws: (any Error).self) { try archive.discardDamaged() }
    var flipped = good
    flipped[flipped.count - 3] ^= 1
    for bad in [Data(), Data(good.prefix(14)), flipped, good + Data([2])] {
      try bad.write(to: archive.file)
      #expect(throws: (any Error).self) { try archive.read() }
      #expect(throws: (any Error).self) {
        try archive.write(roll, title: "B", replacing: ProofRoll())
      }
      #expect(try Data(contentsOf: archive.file) == bad)
    }
    try archive.discardDamaged()
    #expect(try archive.read() == nil)
  }

  @Test func refusesLinksAndOversizedFiles() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let original = folder.appending(path: "original.tif")
    try Data([1, 2, 3]).write(to: original)
    try FileManager.default.createSymbolicLink(at: archive.file, withDestinationURL: original)
    #expect(throws: (any Error).self) { try archive.read() }
    #expect(throws: (any Error).self) { try archive.discardDamaged() }
    #expect(throws: (any Error).self) {
      try archive.write(sample(), title: "A", replacing: ProofRoll())
    }
    #expect(try Data(contentsOf: original) == Data([1, 2, 3]))
    try FileManager.default.removeItem(at: archive.file)
    try Data().write(to: archive.file)
    let handle = try FileHandle(forWritingTo: archive.file)
    try handle.truncate(atOffset: 512 * 1024 * 1024)
    try handle.close()
    #expect(throws: (any Error).self) { try archive.read() }
  }

  @Test @MainActor func restoreWithoutOriginalAndFailedWritesKeepSessionIntact() async throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let studio = Studio()
    studio.proofArchive = archive
    let initial = try sample()
    try await studio.saveProofRoll(initial, title: "Sài Gòn")
    let restarted = Studio()
    restarted.proofArchive = archive
    try await restarted.restoreProofRoll()
    #expect(restarted.strip == nil && restarted.source == nil)
    #expect(restarted.proofRoll.revision == initial.revision)
    #expect(restarted.proofTitle == "Sài Gòn")
    let updated = ProofRoll(entries: initial.entries, label: initial.label)
    try await studio.saveProofRoll(updated, title: "Chiều")
    await #expect(throws: ProofArchive.Problem.self) {
      try await restarted.saveProofRoll(ProofRoll(), title: "")
    }
    #expect(restarted.proofRoll.count == 1 && restarted.proofTitle == "Sài Gòn")
    try await restarted.restoreProofRoll()
    #expect(restarted.proofTitle == "Chiều")
    try await restarted.saveProofRoll(ProofRoll(), title: "")
    #expect(restarted.proofRoll.isEmpty && restarted.proofTitle.isEmpty)
    #expect(!archive.exists)
  }

  @Test func refusesInvalidSlotAndDuplicateEntryBeforeWriting() throws {
    defer { try? FileManager.default.removeItem(at: folder) }
    let original = try sample()
    let strip = try #require(original.entries.first)
    let wrong = ProofRoll.Entry(
      id: strip.id, title: "", label: strip.label, name: "A", numbers: [42], proof: strip.proof)
    for entries in [[wrong], [strip, strip]] {
      let broken = ProofRoll(entries: entries, label: original.label)
      #expect(throws: ProofArchive.Problem.self) {
        try archive.write(broken, title: "", replacing: ProofRoll())
      }
      #expect(!archive.exists)
    }
  }
}
