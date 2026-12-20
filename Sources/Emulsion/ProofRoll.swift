import Foundation

/// A proof roll keeps rendered thumbnails, never the original scanner rasters.
struct ProofRoll: Sendable {
  struct Entry: Identifiable, Sendable {
    let id: UUID
    let title: String
    let label: FilmLabel
    let name: String
    let numbers: [Int]
    let proof: ContactSheet
  }

  let revision: UUID
  let entries: [Entry]
  let label: FilmLabel
  var count: Int { entries.reduce(0) { $0 + $1.numbers.count } }
  var isEmpty: Bool { entries.isEmpty }

  init() {
    self.init(entries: [], label: FilmLabel())
  }

  init(entries: [Entry], label: FilmLabel, revision: UUID = UUID()) {
    self.revision = revision
    self.entries = entries
    self.label = label
  }

  func adding(_ proof: ContactSheet, label incoming: FilmLabel, name: String, title: String = "")
    throws -> Self
  {
    guard proof.fullRoll, incoming.isValid else { throw CocoaError(.fileReadCorruptFile) }
    let numbers = try proof.filmNumbers(incoming)
    let stock = incoming.stock.trimmingCharacters(in: .whitespacesAndNewlines)
    if let first = entries.first?.proof {
      guard proof.negative == first.negative, proof.scannedEdges == first.scannedEdges,
        (label.firstA == true) == (incoming.firstA == true)
      else { throw Problem.appearance }
      guard
        stock.isEmpty || label.stock.isEmpty
          || stock.caseInsensitiveCompare(label.stock) == .orderedSame
      else { throw Problem.stock }
      if let known = label.dxCode, let code = incoming.dxCode,
        code.compare(known, options: .numeric) != .orderedSame
      {
        throw Problem.stock
      }
      let taken = Set(entries.flatMap(\.numbers))
      if let conflict = numbers.first(where: taken.contains) { throw Problem.overlap(conflict) }
    }
    let descending = isEmpty ? incoming.descending : label.descending
    let anchor = FilmLabel(
      stock: label.stock.isEmpty ? stock : label.stock, first: descending ? 40 : 1,
      descending: descending, firstA: incoming.firstA, format: incoming.format,
      dxCode: label.dxCode ?? incoming.dxCode)
    let entry = Entry(
      id: UUID(), title: title, label: incoming, name: name, numbers: numbers, proof: proof)
    return Self(entries: entries + [entry], label: anchor)
  }

  func removing(_ id: Entry.ID) -> Self {
    let remaining = entries.filter { $0.id != id }
    return remaining.isEmpty ? Self() : Self(entries: remaining, label: label)
  }

  func sheet() throws -> ContactSheet {
    guard let first = entries.first else { throw CocoaError(.fileReadCorruptFile) }
    let tiles = entries.flatMap { entry in
      zip(entry.proof.tiles, entry.numbers).map { tile, number in
        ContactSheet.Tile(
          image: tile.image, number: label.descending ? 41 - number : number,
          partial: tile.partial, simulated: tile.simulated, dimensions: tile.dimensions)
      }
    }
    return ContactSheet(assembled: tiles, template: first.proof)
  }

  enum Problem: LocalizedError, Equatable {
    case overlap(Int)
    case stock
    case appearance

    var errorDescription: String? {
      switch self {
      case .overlap(let number):
        tr(
          "Khung \(number) đã có trong cuộn. Đổi số đầu dải hoặc gỡ dải cũ.",
          "Frame \(number) is taken. Change First frame or remove the earlier strip.")
      case .stock:
        tr(
          "Tên phim hoặc mã DX khác với cuộn đang ghép. Kiểm tra lại thông tin phim.",
          "The film stock or DX code differs from the roll. Check the film details.")
      case .appearance:
        tr(
          "Chọn cùng loại bản in và kiểu viền như các dải đã ghép.",
          "Match the roll’s print type and Scanned edges setting.")
      }
    }
  }
}

extension ContactSheet {
  fileprivate init(assembled: [Tile], template: ContactSheet) {
    tiles = assembled
    layout = template.layout
    negative = template.negative
    base = template.base
    scannedEdges = template.scannedEdges
    fullRoll = true
  }
}
