import CoreGraphics
import Foundation

/// A reusable grade has no dependency on the source file, frame bounds or scanner calibration.
struct FilmProfile: Equatable, Sendable {
  private static let byteLimit = 16 * 1024

  // Keep the portable fields explicit so future frame-specific edits stay private by default.
  private struct Settings: Codable, Equatable, Sendable {
    let exposure, contrast, saturation: Double
    let cyan, magenta, yellow: Double
    let zone: Int
    let gamma: Double
    let negative, dust, monochrome: Bool
    let blackPoint, whitePoint, midtone: Double
    let sharpness: Double
    let radius: Int
    let autoColor: Bool?
    let grainAware: Bool?

    init(_ edit: Adjust) {
      exposure = edit.exposure
      contrast = edit.contrast
      saturation = edit.saturation
      cyan = edit.cyan
      magenta = edit.magenta
      yellow = edit.yellow
      zone = edit.zone
      gamma = edit.gamma
      negative = edit.negative
      dust = edit.dust
      monochrome = edit.monochrome
      blackPoint = edit.blackPoint
      whitePoint = edit.whitePoint
      midtone = edit.midtone
      sharpness = edit.sharpness
      radius = edit.radius
      autoColor = edit.autoColor
      grainAware = edit.grainAware == true ? true : nil
    }

    func applying(to local: Adjust) -> Adjust {
      Adjust(
        exposure: exposure, contrast: contrast, saturation: saturation,
        cyan: cyan, magenta: magenta, yellow: yellow, zone: zone, gamma: gamma,
        turns: local.turns, mirrored: local.mirrored, negative: negative, dust: dust,
        monochrome: monochrome, blackPoint: blackPoint, whitePoint: whitePoint,
        midtone: midtone, sharpness: sharpness, radius: radius, filmBase: local.filmBase,
        autoColor: autoColor, grainAware: grainAware, fullBorder: local.fullBorder,
        whiteFrame: local.whiteFrame)
    }
  }

  private struct Document: Codable {
    let version: Int
    let name: String
    let settings: Settings
  }

  let name: String
  private let settings: Settings

  init(name: String, adjust: Adjust) throws {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...80).contains(trimmed.count), trimmed.utf8.count <= 1024,
      trimmed.rangeOfCharacter(from: .controlCharacters.union(.newlines)) == nil
    else {
      throw Scanner.Failure(
        tr(
          "Đặt tên từ 1 đến 80 ký tự trên một dòng.",
          "Use a single-line name of 1 to 80 characters."))
    }
    guard adjust.isValid else {
      throw Scanner.Failure(tr("Thông số chỉnh ảnh không hợp lệ.", "Invalid image settings."))
    }
    self.name = trimmed
    settings = Settings(adjust)
  }

  func applying(to local: Adjust) -> Adjust {
    settings.applying(to: local)
  }

  func encode() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(Document(version: 1, name: name, settings: settings))
  }

  static func decode(_ data: Data) throws -> FilmProfile {
    guard data.count <= byteLimit else {
      throw Scanner.Failure(tr("Tệp preset lớn hơn 16 KB.", "Preset file exceeds 16 KB."))
    }
    let document: Document
    do {
      document = try JSONDecoder().decode(Document.self, from: data)
    } catch {
      throw Scanner.Failure(
        tr(
          "Chọn tệp JSON chứa preset màu của Emulsion.", "Choose an Emulsion film preset JSON file."
        ))
    }
    guard document.version == 1 else {
      throw Scanner.Failure(tr("Phiên bản preset chưa được hỗ trợ.", "Unsupported preset version."))
    }
    return try FilmProfile(name: document.name, adjust: document.settings.applying(to: Adjust()))
  }

  static func read(_ file: URL) throws -> FilmProfile {
    guard file.isFileURL, file.pathExtension.lowercased() == "json",
      try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
    else {
      throw Scanner.Failure(tr("Chọn một tệp preset JSON.", "Choose a preset JSON file."))
    }
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    return try decode(try handle.read(upToCount: byteLimit + 1) ?? Data())
  }

  static func load(_ file: URL) async throws -> FilmProfile {
    try await background { try read(file) }
  }

  func write(to file: URL) async throws {
    guard file.isFileURL, file.pathExtension.lowercased() == "json" else {
      throw Scanner.Failure(tr("Lưu preset dưới dạng JSON.", "Save the preset as JSON."))
    }
    try await background {
      let data = try encode()
      try Task.checkCancellation()
      do {
        try data.write(to: file, options: .withoutOverwriting)
      } catch CocoaError.fileWriteFileExists {
        throw Scanner.Failure(
          tr("Tệp đã tồn tại. Hãy chọn tên mới.", "File already exists. Choose a new name."))
      }
    }
  }
}

/// Captures the preview's destination before any asynchronous rendering starts.
struct FilmProfileTarget: Equatable, Sendable {
  let selected: Bool
  let indices: [Int]
  let previewIndex: Int?
  private let id: UUID
  private let index: Int
  private let crops: [CGRect]
  private let edits: [Adjust]

  @MainActor init(_ studio: Studio, selected: Bool) {
    self.selected = selected
    id = studio.id
    index = studio.index
    crops = studio.frames.map(\.rect)
    edits = studio.edits
    indices = selected ? studio.selectedIndices : [studio.index]
    previewIndex = indices.contains(studio.index) ? studio.index : indices.first
  }

  @MainActor func validate(_ studio: Studio) throws {
    try Task.checkCancellation()
    guard self == FilmProfileTarget(studio, selected: selected), !indices.isEmpty,
      studio.frames.count == studio.edits.count, studio.frames.count == studio.thumbs.count,
      studio.frames.count == studio.included.count,
      indices.allSatisfy(studio.frames.indices.contains)
    else {
      throw Scanner.Failure(
        tr(
          "Các khung đã thay đổi. Hãy xem lại trước khi áp dụng.",
          "The frames changed. Review the preview before applying."))
    }
  }
}

extension Studio {
  func previewProfile(_ profile: FilmProfile, for selection: FilmProfileTarget) async throws
    -> [CGImage]
  {
    try selection.validate(self)
    guard let strip, let i = selection.previewIndex else { throw CocoaError(.fileReadNoSuchFile) }
    let pair = [edits[i], profile.applying(to: edits[i])]
    let images = try await RenderPool.render(
      strip, frames: [frames[i], frames[i]], edits: pair, size: 800, measure: false)
    try selection.validate(self)
    return images.map(\.image)
  }

  func applyProfile(_ profile: FilmProfile, to selection: FilmProfileTarget) async throws {
    try selection.validate(self)
    guard let strip, let preview = selection.previewIndex else {
      throw CocoaError(.fileReadNoSuchFile)
    }
    let indices = selection.indices
    let values = indices.map { profile.applying(to: edits[$0]) }
    guard values != indices.map({ edits[$0] }) else { return }
    let images = try await RenderPool.thumbnails(
      strip, frames: indices.map { frames[$0] }, edits: values)
    try selection.validate(self)

    var updated = edits
    var thumbnails = thumbs
    for (position, i) in indices.enumerated() {
      updated[i] = values[position]
      thumbnails[i] = images[position]
    }
    edits = updated
    thumbs = thumbnails
    index = preview
    mode = 0
    resetComparison()
  }
}
