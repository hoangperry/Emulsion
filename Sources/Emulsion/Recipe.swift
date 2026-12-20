import SwiftUI
import UniformTypeIdentifiers

struct FilmLabel: Equatable, Codable, Sendable {
  var stock = ""
  var first = 1
  var descending = false
  var reversed: Bool?
  var firstA: Bool?
  var format: EdgeFormat?
  var dxCode: String?

  var stockText: String {
    get { stock }
    set {
      stock = String(
        newValue.components(separatedBy: .newlines.union(.controlCharacters))
          .joined(separator: " ").prefix(40))
    }
  }

  static func stripIndex(_ index: Int, count: Int, reversed: Bool) -> Int {
    reversed ? count - 1 - index : index
  }

  func exportNumber(at index: Int, count: Int) -> Int {
    number(at: Self.stripIndex(index, count: count, reversed: reversed == true))
  }

  var isValid: Bool {
    if let dxCode {
      guard let match = dxCode.wholeMatch(of: /([0-9]{1,3})-([0-9]{1,2})/),
        let product = Int(match.1), let generation = Int(match.2),
        (1...127).contains(product), (0...15).contains(generation)
      else { return false }
    }
    return (0...99).contains(first) && stock.count <= 40
      && stock.rangeOfCharacter(from: .newlines.union(.controlCharacters)) == nil
  }

  // Negative numbers identify frames beyond the start of a descending roll.
  func number(at index: Int) -> Int {
    let value = tick(at: index)
    return value < 0 ? (value - 1) / 2 : value / 2
  }

  private func tick(at index: Int) -> Int {
    first * 2 + (firstA == true ? 1 : 0) + (descending ? -index : index) * (format == .half ? 1 : 2)
  }

  func suffix(at index: Int) -> String {
    tick(at: index).isMultiple(of: 2) ? "" : "A"
  }

  func exportName(at index: Int, count: Int) -> String {
    let position = Self.stripIndex(index, count: count, reversed: reversed == true)
    return String(format: "%02d", number(at: position)) + suffix(at: position)
  }
}

struct Recipe: Codable {
  let version: Int
  let width, height: Int
  let areas: [CGRect]
  let partial: [Bool]
  let edits: [Adjust]
  let included: [Bool]
  let filmLabel: FilmLabel?
  var format: FilmFormat?
  var frames: [Frame] { zip(areas, partial).map { Frame(rect: $0, partial: $1) } }

  fileprivate func validate(_ image: Raster) throws {
    let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    guard version == 1, width == image.width, height == image.height,
      (1...64).contains(areas.count), areas.count == partial.count,
      areas.count == edits.count, edits.count == included.count,
      edits.allSatisfy(\.isValid), filmLabel?.isValid != false,
      edits.compactMap(\.rollBalance).allSatisfy({
        $0.accepts(filmLabel ?? FilmLabel()) && (format == nil || format == $0.format)
      }),
      areas.allSatisfy({
        $0.size.width >= 1 && $0.size.height >= 1 && bounds.contains($0)
      })
    else {
      throw Scanner.Failure(
        tr(
          "Công thức không hợp lệ hoặc kích thước ảnh không khớp.",
          "The recipe is invalid or the image dimensions don’t match."))
    }
  }
  static func encode(
    _ image: Raster, _ frames: [Frame], _ edits: [Adjust], _ included: [Bool],
    filmLabel: FilmLabel? = nil, format: FilmFormat? = nil
  )
    throws -> Data
  {
    let value = Recipe(
      version: 1, width: image.width, height: image.height, areas: frames.map(\.rect),
      partial: frames.map(\.partial), edits: edits, included: included, filmLabel: filmLabel,
      format: format)
    try value.validate(image)
    return try JSONEncoder().encode(value)
  }
  static func read(_ file: URL) async throws -> Recipe {
    try await background {
      guard file.isFileURL, file.pathExtension.lowercased() == "json",
        try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
      else {
        throw Scanner.Failure(
          tr(
            "Chọn tệp JSON chứa công thức của dải phim.",
            "Choose the JSON recipe for this filmstrip."
          ))
      }
      let handle = try FileHandle(forReadingFrom: file)
      defer { try? handle.close() }
      return try parse(try handle.read(upToCount: 256 * 1024 + 1) ?? Data())
    }
  }

  private static func parse(_ data: Data) throws -> Recipe {
    guard data.count <= 256 * 1024 else { throw CocoaError(.fileReadTooLarge) }
    return try JSONDecoder().decode(Recipe.self, from: data)
  }

  static func decode(_ data: Data, for image: Raster) throws -> Recipe {
    let value = try parse(data)
    try value.validate(image)
    return value
  }
}

extension Studio {
  var selectedIndices: [Int] { included.indices.filter { included[$0] } }

  func syncColors() async throws {
    guard let strip else { return }
    let current = adjust
    let values = edits.map { previous in
      var value = current
      value.turns = previous.turns
      value.mirrored = previous.mirrored
      value.fullBorder = previous.fullBorder
      value.whiteFrame = previous.whiteFrame
      return value
    }
    let images = try await RenderPool.thumbnails(strip, frames: frames, edits: values)
    try Task.checkCancellation()
    edits = values
    thumbs = images.map { $0 }
    resetComparison()
  }

  func syncWhiteFrames() {
    let selection = selectedIndices
    guard selection.allSatisfy(edits.indices.contains) else { return }
    let enabled = adjust.whiteFrame
    var updated = edits
    for i in selection { updated[i].whiteFrame = enabled }
    edits = updated
  }

  func addFrame(_ rect: CGRect) {
    guard let strip, frames.count < 64, rect.width >= 8, rect.height >= 8,
      CGRect(x: 0, y: 0, width: strip.image.width, height: strip.image.height).contains(rect)
    else { return }
    let value = adjust
    frames.append(Frame(rect: rect))
    edits.append(value)
    included.append(true)
    thumbs.append(nil)
    index = frames.count - 1
  }

  func removeFrame() {
    guard frames.count > 1, frames.indices.contains(index) else { return }
    let removed = index
    index = max(0, index - 1)
    frames.remove(at: removed)
    edits.remove(at: removed)
    included.remove(at: removed)
    thumbs.remove(at: removed)
    resetComparison()
  }

  func restoreFrames() {
    guard let strip else { return }
    index = 0
    frames = strip.frames
    edits = Array(repeating: initialAdjust, count: frames.count)
    thumbs = originalThumbs.map { $0 }
    included = Array(repeating: true, count: frames.count)
    resetComparison()
  }

  func saveRecipe() {
    guard let strip, let source else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.json]
    panel.nameFieldStringValue = source.deletingPathExtension().lastPathComponent + ".json"
    guard panel.runModal() == .OK, let file = panel.url else { return }
    do {
      let data = try Recipe.encode(
        strip.image, frames, edits, included, filmLabel: filmLabel, format: installedFormat)
      try data.write(to: file, options: .atomic)
    } catch { self.error = error.localizedDescription }
  }

  func openRecipe() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.json]
    guard panel.runModal() == .OK, let file = panel.url else { return }
    start(tr("Đang nạp công thức", "Loading recipe")) { try await self.applyRecipe(file) }
  }

  func applyRecipe(_ file: URL) async throws {
    try await applyRecipe(Recipe.read(file))
  }

  func applyRecipe(_ recipe: Recipe) async throws {
    guard let strip else { throw CocoaError(.fileReadCorruptFile) }
    try recipe.validate(strip.image)
    if let format = recipe.format, format != installedFormat {
      throw Scanner.Failure(
        tr("Mở lại ảnh với khổ phim ", "Reopen the image with film format ") + format.title)
    }
    try RollBalance.validate(
      recipe.edits, source: source, cameraNegative: cameraNegative, format: installedFormat,
      label: filmLabel)
    let images = try await RenderPool.thumbnails(
      strip, frames: recipe.frames, edits: recipe.edits)
    try Task.checkCancellation()
    self.index = 0
    self.frames = recipe.frames
    self.edits = recipe.edits
    self.included = recipe.included
    self.filmLabel = recipe.filmLabel ?? FilmLabel()
    self.thumbs = images.map { $0 }
    self.resetComparison()
  }
}
