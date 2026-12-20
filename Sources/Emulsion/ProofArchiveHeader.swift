import CoreGraphics
import Foundation

extension ProofArchive {
  struct Header: Codable {
    let version: Int
    let revision: UUID
    let label: FilmLabel
    let title: String
    let strips: [StripRecord]

    init(roll: ProofRoll, title: String) {
      version = 1
      revision = roll.revision
      label = roll.label
      self.title = title
      strips = roll.entries.map(StripRecord.init)
    }

    func validate() throws {
      guard version == 1, label.isValid, label.format != .half,
        label.first == (label.descending ? 40 : 1), Self.validTitle(title),
        (1...40).contains(strips.count), Set(strips.map(\.id)).count == strips.count,
        let first = strips.first
      else { throw Problem.damaged }
      var used = Set<Int>()
      for strip in strips {
        guard strip.negative == first.negative, strip.scannedEdges == first.scannedEdges,
          !strip.name.isEmpty, strip.name.utf8.count <= 1024, !strip.name.contains("/"),
          Self.validTitle(strip.title), strip.label.isValid, strip.label.format != .half,
          (strip.label.firstA == true) == (label.firstA == true),
          (1...40).contains(strip.tiles.count), strip.numbers.count == strip.tiles.count
        else { throw Problem.damaged }
        for (tile, number) in zip(strip.tiles, strip.numbers) {
          guard tile.valid, (1...40).contains(number), used.insert(number).inserted,
            strip.label.number(at: tile.number - 1) == number
          else { throw Problem.damaged }
        }
      }
    }

    private static func validTitle(_ title: String) -> Bool {
      title.utf8.count <= 4096 && title.count <= 128 && !title.contains("\0")
    }

    func restore(_ read: (Int) throws -> Data) throws -> ProofRoll {
      let entries = try strips.map { strip in
        let tiles = try strip.tiles.map { tile in
          try tile.restore(read(tile.width * tile.height * 6))
        }
        let proof = ContactSheet(previews: tiles, record: strip)
        return ProofRoll.Entry(
          id: strip.id, title: strip.title, label: strip.label, name: strip.name,
          numbers: strip.numbers, proof: proof)
      }
      return ProofRoll(entries: entries, label: label, revision: revision)
    }
  }

  struct StripRecord: Codable {
    let id: UUID
    let name: String
    let title: String
    let label: FilmLabel
    let numbers: [Int]
    let negative: Bool
    let scannedEdges: Bool
    let base: FilmBase?
    let tiles: [TileRecord]

    init(_ entry: ProofRoll.Entry) {
      id = entry.id
      name = entry.name
      title = entry.title
      label = entry.label
      numbers = entry.numbers
      negative = entry.proof.negative
      scannedEdges = entry.proof.scannedEdges
      base = entry.proof.base
      tiles = entry.proof.tiles.map(TileRecord.init)
    }
  }

  struct TileRecord: Codable {
    let width, height, number: Int
    let dimensions: CGSize
    let partial, simulated: Bool

    init(_ tile: ContactSheet.Tile) {
      width = tile.image.width
      height = tile.image.height
      number = tile.number
      dimensions = tile.dimensions
      partial = tile.partial
      simulated = tile.simulated
    }

    var valid: Bool {
      // A 3,600 px roll allows 550 px per cell, including the rebate.
      (1...550).contains(width) && (1...550).contains(height) && (1...64).contains(number)
        && (1...120_000_000).contains(dimensions.width)
        && (1...120_000_000).contains(dimensions.height)
    }

    func restore(_ bytes: Data) throws -> ContactSheet.Tile {
      guard let space = CGColorSpace(name: CGColorSpace.sRGB),
        let provider = CGDataProvider(data: bytes as CFData),
        let image = CGImage(
          width: width, height: height, bitsPerComponent: 16, bitsPerPixel: 48,
          bytesPerRow: width * 6, space: space, bitmapInfo: .byteOrder16Little,
          provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
      else { throw CocoaError(.fileReadUnknown) }
      return ContactSheet.Tile(
        image: image, number: number, partial: partial, simulated: simulated, dimensions: dimensions
      )
    }
  }
}

extension ContactSheet {
  fileprivate init(previews: [Tile], record: ProofArchive.StripRecord) {
    tiles = previews
    layout = ContactSheetLayout(film: Array(repeating: 1.5, count: 40), fullRoll: true)
    negative = record.negative
    base = record.base
    scannedEdges = record.scannedEdges
    fullRoll = true
  }
}
