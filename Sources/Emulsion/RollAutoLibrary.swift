import Foundation

/// The catalog determines roll membership. A filename or matching stock alone
/// never authorizes taking a balance from a different roll.
private struct RollTarget: Sendable {
  let session: UUID
  let source: URL
  let cameraNegative: Bool
  let capture: RollCapture
  let format: FilmFormat
  let label: FilmLabel
  let strip: Strip
  let frames: [Frame]
  let edits: [Adjust]
  let included: [Bool]

  @MainActor init(_ studio: Studio) throws {
    guard let original = studio.source, let strip = studio.strip,
      studio.initialAdjust.negative, studio.frames.count == studio.edits.count,
      studio.frames.count == studio.included.count,
      let capture = RollCapture.identify(original, cameraNegative: studio.cameraNegative)
    else { throw RollBalance.mismatch }
    session = studio.id
    source = original.standardizedFileURL
    self.strip = strip
    cameraNegative = studio.cameraNegative
    self.capture = capture
    format = studio.installedFormat
    label = studio.filmLabel
    frames = studio.frames
    edits = studio.edits
    included = studio.included
  }

  @MainActor func check(_ studio: Studio) throws {
    try Task.checkCancellation()
    guard studio.id == session, studio.source?.standardizedFileURL == source,
      studio.cameraNegative == cameraNegative, studio.installedFormat == format,
      studio.filmLabel == label, studio.edits == edits, studio.included == included,
      studio.frames.map(\.rect) == frames.map(\.rect),
      studio.frames.map(\.partial) == frames.map(\.partial)
    else { throw CancellationError() }
  }

  func member(in rolls: [LibraryRoll]) async throws -> (LibraryRoll, FilmLabel) {
    let containing = rolls.filter { $0.strips.contains { $0.source == source } }
    guard containing.count == 1, let roll = containing.first,
      let current = roll.strips.first(where: { $0.source == source })
    else {
      throw Scanner.Failure(
        tr(
          "Vào Công cụ → Thư viện phim để lưu dải này và một dải khác vào cùng cuộn.",
          "In Tools → Film Library, save this strip and another strip to the same roll."))
    }
    guard current.cameraNegative == cameraNegative, (current.format ?? .standard) == format
    else { throw RollBalance.mismatch }
    let saved = try await current.decoded(for: strip)
    return (roll, saved.filmLabel ?? FilmLabel())
  }

  private func stockIdentity(_ labels: [FilmLabel]) throws -> FilmLabel {
    let stocks = Set(labels.map { RollBalance.normalized($0.stock) }.filter { !$0.isEmpty })
    let codes = Set(labels.compactMap(\.dxCode))
    guard stocks.count <= 1, codes.count <= 1 else { throw RollBalance.mismatch }
    return FilmLabel(stock: stocks.first ?? "", dxCode: codes.first)
  }

  func compatible(_ profile: RollBalance, roll: LibraryRoll, saved: FilmLabel) -> Bool {
    profile.isValid && profile.roll == roll.id && profile.capture == capture
      && profile.format == format && profile.accepts(label) && profile.accepts(saved)
      && profile.accepts(FilmLabel(stock: roll.stock))
  }

  func estimate(_ roll: LibraryRoll, saved: FilmLabel) async throws -> RollBalance {
    var labels = [label, saved, FilmLabel(stock: roll.stock)]
    _ = try stockIdentity(labels)
    if let locked = roll.lockedBalance {
      guard compatible(locked, roll: roll, saved: saved) else { throw RollBalance.mismatch }
      return locked
    }
    var samples = [try RollSample.measure(strip, frames: frames, edits: edits, included: included)]
    // Decode one original at a time. Only its small set of quantiles survives the call.
    for sibling in roll.strips where sibling.source != source {
      try Task.checkCancellation()
      guard (sibling.format ?? .standard) == format,
        RollCapture.identify(sibling.source, cameraNegative: sibling.cameraNegative) == capture
      else { continue }
      if let (sample, otherLabel) = try await measure(sibling) {
        samples.append(sample)
        labels.append(otherLabel)
      }
    }
    return try RollBalance.fit(
      samples, roll: roll.id, capture: capture, format: format,
      label: stockIdentity(labels))
  }

  private func measure(_ entry: LibraryStrip) async throws -> (RollSample, FilmLabel)? {
    let values = try entry.source.resourceValues(forKeys: [.isRegularFileKey])
    guard values.isRegularFile == true else { throw CocoaError(.fileReadCorruptFile) }
    let original = try Studio.readStrip(
      entry.source, cameraNegative: entry.cameraNegative, format: format)
    let recipe = try await entry.decoded(for: original)
    guard
      let sample = try RollSample.measure(
        original, frames: recipe.frames, edits: recipe.edits, included: recipe.included)
    else { return nil }
    return (sample, recipe.filmLabel ?? FilmLabel())
  }
}

extension Studio {
  func applyRollAuto(store: LibraryStore = LibraryStore()) async throws {
    let target = try RollTarget(self)
    let profile = try await backgroundRollEstimate(target, store: store)
    try target.check(self)
    try await changeBalance(indices: Array(edits.indices)) { prior in
      var next = prior
      next.autoColor = true
      next.rollBalance = profile
      return next
    }
  }

  nonisolated private func backgroundRollEstimate(_ target: RollTarget, store: LibraryStore)
    async throws -> RollBalance
  {
    let catalog = try store.read()
    let (roll, saved) = try await target.member(in: catalog)
    let result = try await target.estimate(roll, saved: saved)
    guard try store.read().first(where: { $0.id == roll.id }) == roll else {
      throw Scanner.Failure(
        tr("Thư viện đã thay đổi. Hãy thử lại.", "The library changed. Try again."))
    }
    return result
  }

  func useStripAuto() async throws {
    let affected = edits.indices.filter { edits[$0].rollBalance != nil }
    try await changeBalance(indices: affected) { prior in
      var next = prior
      next.rollBalance = nil
      next.autoColor = true
      return next
    }
  }

  func setRollLock(_ value: RollBalance?, store: LibraryStore = LibraryStore()) async throws {
    let target = try RollTarget(self)
    let catalog = try await background { try store.read() }
    let (roll, saved) = try await target.member(in: catalog)
    try target.check(self)
    if let value {
      guard roll.lockedBalance == nil, adjust.rollBalance == value,
        target.compatible(value, roll: roll, saved: saved)
      else { throw RollBalance.mismatch }
    }
    let updated = catalog.map { previous in
      guard previous.id == roll.id else { return previous }
      var next = previous
      next.lockedBalance = value
      return next
    }
    try await background { try store.write(updated, replacing: catalog) }
  }
}
