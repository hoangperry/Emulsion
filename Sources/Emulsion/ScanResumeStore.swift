import CryptoKit
import Darwin
import Foundation
import Observation

@MainActor @Observable final class ScanResumeStore {
  enum Confirmation { case new, stationary, aligned, manual }
  enum Alignment { case matched, changed, manual }

  let file: URL
  private(set) var queue: ScanResumePlan?
  private var unreadable = false
  var hasQueue: Bool { queue != nil || unreadable }
  private(set) var alignment: Alignment?
  private static let limit = 256 * 1024

  init(folder: URL = URL.applicationSupportDirectory.appending(path: "Emulsion/ScanResume")) {
    file = folder.appendingPathComponent("Queue.plist")
    refresh()
  }

  func refresh() {
    do {
      let saved = try read()
      if queue != saved { alignment = nil }
      queue = saved
      unreadable = false
    } catch {
      unreadable = true
      queue = nil
      alignment = nil
    }
  }

  func clearAlignment() { alignment = nil }

  func inspectPreview(_ raster: Raster, dpi: Int, mount: ScanMount, format: FilmFormat) {
    guard let queue, queue.mount == mount, queue.format == format else {
      alignment = nil
      return
    }
    if queue.hasReference {
      alignment = queue.matchesPreview(raster, dpi: dpi) ? .matched : .changed
    } else {
      alignment = queue.coversPreview(raster, dpi: dpi) ? .manual : .changed
    }
  }

  func accepts(_ confirmation: Confirmation, for plan: ScanResumePlan) -> Bool {
    if confirmation == .new { return plan.completed.isEmpty }
    if plan.isComplete { return true }
    if plan.pair != nil { return confirmation == .aligned && alignment == .matched }
    if plan.hasReference { return confirmation == .stationary && alignment == .matched }
    return confirmation == .manual && alignment == .manual
  }

  private func read() throws -> ScanResumePlan? {
    let descriptor = Darwin.open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
    if descriptor < 0 && errno == ENOENT { return nil }
    guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
    let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
      info.st_size <= Self.limit, let data = try handle.read(upToCount: Self.limit + 1),
      data.count == info.st_size, data.count > SHA256.Digest.byteCount
    else { throw CocoaError(.fileReadCorruptFile) }
    let body = data.dropFirst(SHA256.Digest.byteCount)
    guard data.starts(with: SHA256.hash(data: body)) else { throw CocoaError(.fileReadCorruptFile) }
    let plan = try PropertyListDecoder().decode(ScanResumePlan.self, from: body)
    try plan.validate()
    return plan
  }

  private func checkpoint(_ plan: ScanResumePlan) throws {
    try plan.validate()
    let body = try PropertyListEncoder().encode(plan)
    let data = Data(SHA256.hash(data: body)) + body
    guard data.count <= Self.limit else { throw CocoaError(.fileWriteOutOfSpace) }
    try data.write(to: file, options: .atomic)
    queue = plan
    unreadable = false
    alignment = nil
  }

  private static var changed: Scanner.Failure {
    Scanner.Failure(
      tr(
        "Hàng đợi đã thay đổi hoặc đang chạy. Hãy kiểm tra lại.",
        "The scan queue changed or is busy. Review it again."))
  }

  private func lock() throws -> Int32 {
    let folder = file.deletingLastPathComponent()
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let descriptor = Darwin.open(folder.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_DIRECTORY)
    guard descriptor >= 0 else { throw CocoaError(.fileWriteNoPermission) }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      Darwin.close(descriptor)
      throw Self.changed
    }
    return descriptor
  }

  func forget() throws {
    let descriptor = try lock()
    defer { Darwin.close(descriptor) }
    let expected = queue
    refresh()
    guard expected == queue else { throw Self.changed }
    if hasQueue && unlinkat(descriptor, file.lastPathComponent, 0) != 0 {
      throw CocoaError(.fileWriteNoPermission)
    }
    queue = nil
    unreadable = false
    alignment = nil
  }

  typealias Capture = @MainActor (ScanPair.Step, CGRect, Int, Int) async throws -> Void

  func run(
    _ plan: ScanResumePlan, confirmation: Confirmation, prepare: () async throws -> Void = {},
    perform: Capture
  ) async throws {
    let descriptor = try lock()
    defer { Darwin.close(descriptor) }
    refresh()
    guard confirmation == .new ? !hasQueue : queue == plan,
      accepts(confirmation, for: plan)
    else { throw Self.changed }
    try plan.validate()
    try await background { try plan.checkFiles() }
    try Task.checkCancellation()
    if plan.awaitingPublication {
      let published = try await background { try plan.publish() }
      guard try read() == plan else { throw Self.changed }
      try checkpoint(published)
    }
    guard !plan.isComplete else { return }
    if confirmation == .new { try checkpoint(plan) }
    alignment = nil
    try await prepare()
    if let pair = plan.pair {
      let done = plan.completed.count
      let level = plan.settings.brightness
      try await pair.run(brightness: level, skipping: done) { step, index, total in
        try await self.capture(
          step, rect: plan.regions[0], index: index, total: total, perform: perform)
      }
    } else {
      let steps = plan.steps
      for index in steps.indices.dropFirst(plan.completed.count) {
        try await capture(
          steps[index], rect: plan.regions[index], index: index + 1, total: steps.count,
          perform: perform)
      }
    }
  }

  private func capture(
    _ step: ScanPair.Step, rect: CGRect, index: Int, total: Int, perform: Capture
  ) async throws {
    try Task.checkCancellation()
    guard let previous = queue, try read() == previous else { throw Self.changed }
    try previous.checkFolder()
    try ScanResumePlan.requireVacant(step.url)
    if index == 0 {
      try await perform(step, rect, index, total)
      return
    }
    let token = UUID()
    let staging = try previous.stagingStep(token: token)
    try ScanResumePlan.requireVacant(staging.url)
    try await perform(staging, rect, index, total)
    // Finish the journal transition even if Cancel arrives after the driver saved a TIFF.
    let staged = try await Task.detached { try previous.staged(token: token) }.value
    guard try read() == previous else { throw Self.changed }
    try checkpoint(staged)
    try checkpoint(staged.publish(recovering: false))
    try Task.checkCancellation()
  }
}
