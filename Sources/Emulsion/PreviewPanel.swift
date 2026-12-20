import SwiftUI
import UniformTypeIdentifiers

struct PreviewPanel: View {
  let studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var detected: Bool
  @State private var separateFrames = true
  @State private var smartBatch = true
  @State private var negative = false
  @State private var exposure = 0.0
  @State private var turns = 0
  @State private var selected = Set<Int>()
  @State private var proof: Page?
  @State private var failure: String?
  @State private var saving = false
  @State private var saved: URL?

  init(studio: Studio) {
    self.studio = studio
    _detected = State(
      initialValue: !studio.candidates.isEmpty
        && (!studio.pinnedAreas.isEmpty || studio.region.isEmpty
          || studio.candidates.first == studio.region)
    )
  }

  private struct Source: Equatable {
    let board: ObjectIdentifier?
    let mount: ScanMount
    let format: FilmFormat
    let dpi: Int
    let areas: [CGRect]
    let separate: Bool
  }

  private struct Request: Equatable {
    let source: Source
    let fullBorder: Bool
    let negative: Bool
    let exposure: Double
    let turns: Int
  }

  private struct Page: Sendable {
    let request: Request
    let preview: PreviewSheet
    let layout: ContactSheetLayout
    let image: CGImage
    let partial: [Bool]
  }

  private var request: Request {
    let manual = studio.mount.contains(studio.region) ? [studio.region] : []
    let source = Source(
      board: studio.board.map { ObjectIdentifier($0) }, mount: studio.mount,
      format: studio.filmFormat, dpi: studio.boardDPI,
      areas: detected ? studio.candidates : manual,
      separate: separateFrames && !studio.filmFormat.isSheet)
    return Request(
      source: source, fullBorder: studio.scanFullBorder && source.format.is35mm, negative: negative,
      exposure: negative ? 0 : exposure, turns: turns)
  }

  private var ready: Bool { proof?.request == request }

  var body: some View {
    let current = request
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Label(tr("Bảng ảnh xem trước", "Preview Contact Sheet"), systemImage: "film.stack")
          .font(.headline)
        Spacer()
        Text(tr("Nguồn", "Source") + " · \(current.source.dpi) dpi · RGB 8-bit")
          .font(.caption.monospaced()).foregroundStyle(.secondary)
        Button(tr("Đóng", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(.horizontal, 20).frame(height: 52)
      Divider()
      HStack(spacing: 0) {
        canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
          .padding(20).background(Color(white: 0.06))
        Divider()
        VStack(spacing: 0) {
          ScrollView { controls.padding(18) }.scrollBounceBehavior(.basedOnSize)
          Divider()
          actions.padding(18)
        }.frame(width: 314)
      }
    }
    .frame(width: 920, height: 590)
    .background(Color(white: 0.12))
    .preferredColorScheme(.dark)
    .tint(amber)
    .disabled(saving)
    .interactiveDismissDisabled(saving)
    .task(id: current) { await refresh(current) }
  }

  @ViewBuilder private var canvas: some View {
    if studio.previewRaster == nil || request.source.areas.isEmpty {
      VStack(spacing: 12) {
        Image(systemName: "viewfinder").font(.largeTitle)
        Text(tr("Chưa có vùng phim", "No film area")).font(.headline)
        Text(
          tr(
            "Đóng bảng này rồi kéo chọn vùng phim trên ảnh xem trước.",
            "Close this sheet and drag over the film in the scanner preview.")
        )
        .foregroundStyle(.secondary)
      }.multilineTextAlignment(.center).frame(maxWidth: 300)
    } else if let proof, proof.request.source == request.source {
      picture(proof.image)
        .shadow(color: .black.opacity(0.5), radius: 9, y: 5)
        .overlay {
          GeometryReader { geometry in
            let scale = geometry.size.width / ContactSheetLayout.width
            ForEach(proof.layout.slots.indices, id: \.self) { i in
              let slot = proof.layout.slots[i]
              PreviewMarker(
                index: i, partial: proof.partial[i], selected: $selected,
                area: proof.preview.regions[i]
              )
              .frame(width: slot.width * scale, height: slot.height * scale)
              .position(x: slot.midX * scale, y: slot.midY * scale)
            }
          }
        }
        .disabled(!ready)
        .overlay { if !ready && failure == nil { ProgressView().controlSize(.small) } }
    } else if let failure {
      Text(failure).foregroundStyle(amber).multilineTextAlignment(.center)
    } else {
      ProgressView(tr("Đang tách khung", "Detecting frames"))
    }
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(tr("Vùng phim", "Film area")).font(.headline)
      Picker(tr("Vùng phim", "Film area"), selection: $detected) {
        Text(
          (studio.pinnedAreas.isEmpty ? tr("Tự nhận", "Detected") : tr("Đã ghim", "Pinned"))
            + " (\(studio.candidates.count))"
        )
        .tag(true).disabled(studio.candidates.isEmpty)
        Text(tr("Vùng đang chọn", "Current area"))
          .tag(false).disabled(!studio.mount.contains(studio.region))
      }.labelsHidden()
      if !studio.filmFormat.isSheet {
        Toggle(tr("Hiện từng khung", "Show individual frames"), isOn: $separateFrames)
      }
      if studio.filmFormat.is35mm { FullBorderToggle(studio: studio) }
      Divider()
      HStack {
        Text(tr("Bản xem trước", "Preview")).font(.headline)
        Spacer()
        Button(tr("Xoay 180°", "Rotate 180°"), systemImage: "rotate.right") {
          turns = turns == 0 ? 2 : 0
        }
      }
      Picker(tr("Bản xem trước", "Preview"), selection: $negative) {
        Text(tr("Dương bản", "Positive")).tag(false)
        Text(tr("Âm bản", "Negative")).tag(true)
      }.labelsHidden()
      HStack {
        Text(tr("Độ sáng", "Exposure"))
        Slider(value: $exposure, in: -1...1, step: 0.1) { Text(tr("Độ sáng", "Exposure")) }
          .labelsHidden()
        Text(String(format: "%+.1f", exposure)).font(.callout.monospacedDigit())
        Button(tr("Đặt lại", "Reset"), systemImage: "arrow.uturn.backward") { exposure = 0 }
          .labelStyle(.iconOnly).disabled(exposure == 0)
      }.disabled(negative)
      Text(
        tr(
          "JPEG lưu toàn bộ bảng. Xoay, độ sáng và âm/dương bản không ảnh hưởng đến TIFF.",
          "JPEG saves the whole proof. Rotation, exposure and polarity won’t affect TIFF scans."
        )
      )
      .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
      Button {
        save()
      } label: {
        Label(tr("Lưu bảng JPEG…", "Save Sheet JPEG…"), systemImage: "square.and.arrow.up")
          .frame(maxWidth: .infinity)
      }.disabled(!ready).controlSize(.large)
      if let saved {
        Button(tr("Hiện trong Finder", "Show in Finder"), systemImage: "folder") {
          NSWorkspace.shared.activateFileViewerSelecting([saved])
        }.buttonStyle(.link)
      }
      if let failure, proof != nil {
        Text(failure).foregroundStyle(amber).font(.callout).textSelection(.enabled)
      }
    }
    .pickerStyle(.segmented)
  }

  private var actions: some View {
    let batch = SmartBatch(
      regions: proof?.preview.regions ?? [], stripIndices: proof?.preview.stripIndices ?? [],
      selection: selected, dpi: studio.dpi, mount: studio.mount, format: studio.filmFormat)
    let areas = smartBatch ? batch.grouped.areas : batch.separate.areas
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(tr("Quét TIFF", "Scan TIFF")).font(.headline)
        Spacer()
        Text(String(studio.dpi) + " dpi · RGB 48-bit").font(.caption.monospacedDigit())
          .foregroundStyle(.secondary)
      }
      batchOptions(batch)
      HStack {
        Button(tr("Chọn hết", "Select All")) {
          selected = Set(proof?.preview.regions.indices ?? 0..<0)
        }.disabled(!ready)
        Button(tr("Bỏ chọn", "Clear")) { selected = [] }.disabled(selected.isEmpty)
        Spacer()
        Text("\(selected.count) / \(proof?.preview.regions.count ?? 0)")
          .font(.callout.monospacedDigit())
      }
      Button {
        guard ready, !areas.isEmpty, studio.job == nil else { return }
        dismiss()
        studio.capturePreviewFrames(areas)
      } label: {
        Text(tr("Quét vùng đã chọn…", "Scan Selected Areas…"))
          .frame(maxWidth: .infinity).foregroundStyle(areas.isEmpty ? Color.primary : .black)
      }
      .buttonStyle(.borderedProminent).controlSize(.large)
      .disabled(!ready || areas.isEmpty || studio.job != nil)
    }
    .fixedSize(horizontal: false, vertical: true)
  }
}

extension PreviewPanel {
  @ViewBuilder private func batchOptions(_ batch: SmartBatch) -> some View {
    if selected.isEmpty || !ready {
      Text(
        tr(
          "Bấm vào ảnh để chọn quét lại. Giữ nguyên vị trí phim.",
          "Click photos to rescan them. Keep the film in place.")
      ).font(.callout).foregroundStyle(.secondary)
    } else if batch.separate.areas.isEmpty {
      Text(tr("Vùng đã chọn vượt giới hạn quét.", "The selection exceeds the scan limit."))
        .font(.callout).foregroundStyle(amber)
      HStack {
        if !separateFrames && !studio.filmFormat.isSheet {
          Button(tr("Tách khung", "Detect Frames")) { separateFrames = true }
        }
        if let dpi = batch.suggestedDPI {
          Button(tr("Dùng \(dpi) dpi", "Use \(dpi) dpi")) { studio.dpi = dpi }
        }
      }
    } else if batch.grouped.areas.count < batch.separate.areas.count {
      Picker(tr("Cách quét", "Scan Mode"), selection: $smartBatch) {
        Text(tr("Gộp khung", "Smart Batch") + " · " + estimate(batch.grouped)).tag(true)
        Text(tr("Quét riêng", "Separate") + " · " + estimate(batch.separate)).tag(false)
      }.pickerStyle(.radioGroup).labelsHidden().font(.callout.monospacedDigit())
      Text(
        smartBatch
          ? tr(
            "Mỗi nhóm khung liền nhau lưu thành một TIFF.", "One TIFF per group of adjacent frames."
          )
          : tr("Mỗi vùng đã chọn lưu thành một TIFF.", "One TIFF per selected area.")
      ).font(.callout).foregroundStyle(.secondary)
    } else {
      Text(estimate(batch.separate) + " · \(batch.separate.areas.count) TIFF")
        .font(.callout.monospacedDigit())
    }
    if ready, let proof, !selected.isDisjoint(with: proof.preview.truncated) {
      Text(FullBorderScan.clippedHint).font(.callout).foregroundStyle(amber)
    }
    if ready, request.source.separate, proof?.preview.hasUnsplitArea == true {
      Text(
        tr(
          "Vùng không tách được sẽ được quét nguyên vùng.",
          "Areas with no frame separation will be scanned in full.")
      ).font(.callout).foregroundStyle(amber)
    }
  }

  private func estimate(_ plan: SmartBatch.Plan) -> String {
    let count = plan.areas.count
    let passes = tr("\(count) lượt", count == 1 ? "1 pass" : "\(count) passes")
    return passes + String(format: " · ≈ %.0f MB", plan.megabytes)
  }
}

extension PreviewPanel {
  private func refresh(_ current: Request) async {
    failure = nil
    saved = nil
    if proof?.request.source != current.source {
      proof = nil
      selected = []
    }
    guard let raster = studio.previewRaster, !current.source.areas.isEmpty else { return }
    let cached = proof?.request.fullBorder == current.fullBorder ? proof?.preview : nil
    do {
      if cached != nil { try await Task.sleep(for: .milliseconds(80)) }
      let result = try await Emulsion.background {
        let source = current.source
        let preview =
          try cached
          ?? PreviewSheet(
            raster, dpi: source.dpi, mount: source.mount, areas: source.areas,
            separateFrames: source.separate, fullBorder: current.fullBorder, format: source.format)
        let sheet = try preview.contactSheet(
          negative: current.negative, exposure: current.exposure, turns: current.turns)
        return Page(
          request: current, preview: preview, layout: sheet.layout,
          image: try sheet.render(title: preview.title), partial: sheet.tiles.map(\.partial))
      }
      guard !Task.isCancelled, current == request else { return }
      proof = result
    } catch is CancellationError {
      return
    } catch {
      if !Task.isCancelled && current == request { failure = error.localizedDescription }
    }
  }

  private func save() {
    guard ready, let proof else { return }
    let panel = NSSavePanel()
    panel.allowedContentTypes = [.jpeg]
    let polarity = negative ? "Negative" : "Positive"
    panel.nameFieldStringValue = "Emulsion-Preview-\(studio.boardDPI)dpi-\(polarity).jpg"
    panel.message = tr("Chọn tên tệp mới cho bảng ảnh.", "Choose a new filename for this sheet.")
    guard panel.runModal() == .OK, let file = panel.url else { return }
    saving = true
    saved = nil
    failure = nil
    Task {
      defer { saving = false }
      do {
        try await Emulsion.background { try ContactSheet.write(proof.image, to: file) }
        saved = file
      } catch CocoaError.fileWriteFileExists {
        failure = tr("Tệp đã tồn tại. Hãy chọn tên mới.", "File already exists. Choose a new name.")
      } catch {
        failure = error.localizedDescription
      }
    }
  }
}

private struct PreviewMarker: View {
  let index: Int
  let partial: Bool
  @Binding var selected: Set<Int>
  let area: CGRect
  @State private var hovering = false

  var body: some View {
    let chosen = selected.contains(index)
    let frame = tr("Khung \(index + 1)", "Frame \(index + 1)")
    let label = partial ? frame + tr(" · thiếu mép", " · partial") : frame
    Button {
      if chosen { selected.remove(index) } else { selected.insert(index) }
    } label: {
      Rectangle()
        .strokeBorder(chosen ? amber : hovering ? .white : .clear, lineWidth: 3)
        .contentShape(Rectangle())
        .overlay(alignment: .topTrailing) {
          if chosen || hovering {
            Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
              .font(.title3).foregroundStyle(chosen ? amber : .white)
              .background(.black.opacity(0.75), in: Circle()).padding(5)
          }
        }
    }
    .buttonStyle(.plain).onHover { hovering = $0 }
    .accessibilityLabel(label).accessibilityAddTraits(chosen ? .isSelected : [])
    .help(label + String(format: " · %.1f × %.1f mm", area.width, area.height))
  }
}
