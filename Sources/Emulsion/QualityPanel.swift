import SwiftUI

struct QualityPanel: View {
  @Bindable var studio: Studio
  @Environment(\.dismiss) private var dismiss
  @State private var reports = [Int: QualitySummary]()
  @State private var errors = [Int: String]()
  @State private var result: QualityCheck?
  @State private var passAdvice: ScannerPassAdvice?
  @State private var rendered: Snapshot?
  @State private var layer = QualityLayer.dust

  var body: some View {
    let request = studio.snapshot
    VStack(spacing: 15) {
      HStack {
        Image(systemName: "viewfinder").foregroundStyle(amber).font(.title)
        Text(tr("Kiểm tra chất lượng khung", "Frame Quality Check"))
          .font(.title2.weight(.semibold))
        Spacer()
        Picker(tr("Đánh dấu", "Overlay"), selection: $layer) {
          ForEach(QualityLayer.allCases, id: \.self) { item in
            Text(item.title).tag(item)
          }
        }.labelsHidden().pickerStyle(.segmented).frame(width: 400)
      }
      HStack(spacing: 12) {
        frameList
        ZStack {
          if let error = errors[studio.index] {
            Label(error, systemImage: "exclamationmark.triangle").padding()
          } else if let result, rendered?.index == request.index, let image = result.image {
            QualityMap(image: image, check: result, layer: layer)
              .id(request.index)
              .opacity(rendered == request ? 1 : 0.5)
              .disabled(rendered != request)
              .overlay { if rendered != request { ProgressView() } }
          } else {
            ProgressView(tr("Đang kiểm tra…", "Inspecting…"))
          }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(Color(white: 0.045), in: RoundedRectangle(cornerRadius: 8))
        sidebar
      }
      Divider()
      HStack {
        Button(tr("Sửa vùng cắt", "Edit Crop")) {
          studio.mode = 3
          dismiss()
        }
        Button(tr("Xem 1:1", "Inspect 1:1")) {
          studio.mode = 0
          studio.actualPixels = true
          dismiss()
        }.disabled(!studio.canInspect)
        Spacer()
        Text(tr("Thay đổi áp dụng cho khung này.", "Edits apply to this frame."))
          .foregroundStyle(.secondary).font(.callout)
        Button(tr("Xong", "Done")) { dismiss() }.keyboardShortcut(.cancelAction)
      }
    }
    .padding(20).frame(width: 924, height: 594)
    .task(id: request) { await inspect(request) }
  }

  private var frameList: some View {
    VStack {
      let count = reports.count + errors.count
      Text(
        tr("Đã kiểm tra \(count)/\(studio.frames.count)", "Checked \(count)/\(studio.frames.count)")
      )
      .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 7) {
            ForEach(studio.frames.indices, id: \.self) { index in
              frameButton(index).id(index)
            }
          }.padding(.trailing, 6)
        }.onAppear { proxy.scrollTo(studio.index, anchor: .center) }
      }
    }.frame(width: 106)
  }

  private func frameButton(_ index: Int) -> some View {
    let current = index == studio.index
    return Button {
      studio.index = index
    } label: {
      VStack(spacing: 4) {
        if studio.thumbs.indices.contains(index), let image = studio.thumbs[index] {
          picture(image).frame(height: 52)
        }
        HStack(spacing: 5) {
          Text(String(format: "%02d", index + 1)).font(.caption.monospacedDigit().bold())
          Spacer()
          if let report = reports[index] {
            if report.framing { Image(systemName: "crop") }
            if report.clipping { Image(systemName: "sun.max") }
            if report.focus == .soft { Image(systemName: "viewfinder") }
            if !report.spots.isEmpty { Image(systemName: "circle.dotted") }
          } else if errors[index] != nil {
            Image(systemName: "exclamationmark.triangle")
          } else {
            Text("…")
          }
        }.font(.system(size: 10))
      }.padding(6)
        .foregroundStyle(current ? amber : Color.primary)
        .background(
          current ? amber.opacity(0.14) : .black.opacity(0.25),
          in: RoundedRectangle(cornerRadius: 5))
    }.buttonStyle(.plain)
      .accessibilityLabel(tr("Khung \(index + 1)", "Frame \(index + 1)"))
      .accessibilityAddTraits(current ? .isSelected : [])
      .help(tr("Cắt · Sáng tối · Độ nét · Bụi", "Crop · Clipping · Focus · Dust"))
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 11) {
      ScrollView {
        VStack(alignment: .leading, spacing: 11) {
          Text(tr("Khung \(studio.index + 1)", "Frame \(studio.index + 1)"))
            .font(.headline).foregroundStyle(amber)
          if rendered == studio.snapshot, let report = result?.summary {
            if let passAdvice {
              ScannerPassReadout(
                advice: passAdvice,
                mount: studio.installedFormat.supports(studio.mount) ? studio.mount : .glass)
              Divider()
            }
            QualityReadout(report: report)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 8)
      }
      Divider()
      Toggle(tr("Giảm đốm bụi", "Reduce Dust Spots"), isOn: $studio.adjust.dust)
      Text(tr("Chỉ sửa đốm đơn lẻ 1 px.", "Only isolated single pixels are repaired."))
        .foregroundStyle(.secondary).font(.caption)
      AdjustmentSlider(tr("Làm nét", "Sharpening"), $studio.adjust.sharpness, 0...3, reset: 0)
      Toggle(
        tr("Làm nét giữ hạt phim", "Grain-aware sharpening"),
        isOn: Binding(
          get: { studio.adjust.grainAware == true },
          set: { studio.adjust.grainAware = $0 ? true : nil }))
      Text(
        tr(
          "Tăng mức làm nét để thấy hiệu ứng trên cạnh, hạn chế khuếch đại hạt.",
          "Raise sharpening to enhance edges while limiting grain amplification.")
      )
      .foregroundStyle(.secondary).font(.caption)
    }
    .controlSize(.small).font(.callout).frame(width: 241)
    .onChange(of: studio.edits) { studio.mode = 0 }
  }

  private func inspect(_ request: Snapshot) async {
    guard let strip = studio.strip, studio.frames.indices.contains(request.index),
      studio.frames.count == studio.edits.count
    else { return }
    if rendered?.index != request.index { result = nil }
    let scan =
      !studio.cameraNegative
      && ["tif", "tiff"].contains(studio.source?.pathExtension.lowercased() ?? "")
    reports[request.index] = nil
    errors[request.index] = nil
    let pending = studio.frames.indices.filter {
      $0 != request.index && reports[$0] == nil && errors[$0] == nil
    }
    for i in [request.index] + pending {
      guard !Task.isCancelled, request == studio.snapshot else { return }
      let frame = studio.frames[i]
      let edit = studio.edits[i]
      do {
        if i == request.index { try await Task.sleep(for: .milliseconds(65)) }
        let (checked, advice) = try await Emulsion.background {
          let checked = try QualityCheck.inspect(
            strip, frame: frame, edit: edit, preview: i == request.index)
          let advice =
            scan && i == request.index
            ? try ScannerPassAdvice.measure(strip, frame: frame, edit: edit, quality: checked) : nil
          return (checked, advice)
        }
        guard !Task.isCancelled, request == studio.snapshot else { return }
        reports[i] = checked.summary
        if i == request.index {
          result = checked
          passAdvice = advice
          rendered = request
        }
      } catch is CancellationError {
        return
      } catch {
        guard !Task.isCancelled, request == studio.snapshot else { return }
        errors[i] = error.localizedDescription
      }
    }
  }
}

enum QualityLayer: CaseIterable {
  case dust, limits, edges, none
  var title: String {
    switch self {
    case .dust: tr("Bản đồ bụi", "Dust Map")
    case .limits: tr("Sáng tối", "Clipping")
    case .edges: tr("Viền", "Edges")
    case .none: tr("Ẩn", "Hide")
    }
  }
}

struct QualityReadout: View {
  let report: QualitySummary
  var body: some View {
    Group {
      if report.reduced {
        Text(tr("Khung trên 32 MP · Kiểm tra ảnh thu nhỏ", "Over 32 MP · Checking a reduced image"))
          .foregroundStyle(amber)
      }
      let spots = report.spots.count
      Label(
        tr("\(spots) đốm nghi bụi", "\(spots) possible dust spots"), systemImage: "circle.dotted")
      Text(
        tr(
          "Tối đa 100 đốm trước khi giảm bụi. Chi tiết nhỏ có thể bị nhận nhầm.",
          "Up to 100 spots before cleanup. Fine details can look like dust.")
      )
      .font(.caption).foregroundStyle(.secondary)
      Divider()
      HStack {
        Text(tr("Đen", "Black") + percent(report.clippedLow)).foregroundStyle(.cyan)
        Spacer()
        Text(tr("Trắng", "White") + percent(report.clippedHigh)).foregroundStyle(.red)
      }.monospacedDigit()
      Text(
        tr(
          "Kênh RGB chạm 0 hoặc 65535. Nếu mất chi tiết, chỉnh lại mức sáng.",
          "Any RGB channel at 0 or 65535. Check Levels if detail is lost.")
      )
      .font(.caption).foregroundStyle(.secondary)
      Divider()
      Label(focus, systemImage: "viewfinder")
      if report.partial {
        Label(tr("Khung có thể thiếu mép", "Possibly incomplete frame"), systemImage: "crop")
          .foregroundStyle(amber)
      }
      if !report.framing {
        Label(tr("Chưa thấy viền thừa", "No obvious border"), systemImage: "crop")
      }
      ForEach(report.edges, id: \.side) { edge in
        let label = edge.yellow ? tr("Viền vàng", "Yellow edge") : tr("Viền thừa", "Border")
        Label("\(label) · \(side(edge.side)) · ~\(edge.depth) px", systemImage: "crop")
          .foregroundStyle(amber)
      }
    }.fixedSize(horizontal: false, vertical: true)
  }

  private func percent(_ count: Int) -> String {
    String(format: " %.2f%%", Double(count) * 100 / Double(report.count))
  }

  private var focus: String {
    switch report.focus {
    case .defined: tr("Có cạnh rõ", "Defined edges")
    case .inconclusive: tr("Chưa đủ chi tiết để đo nét", "Too little detail to assess focus")
    case .soft: tr("Có thể mềm nét · Xem 1:1", "Possibly soft · Inspect 1:1")
    }
  }

  private func side(_ value: QualitySummary.Side) -> String {
    switch value {
    case .top: tr("Trên", "Top")
    case .bottom: tr("Dưới", "Bottom")
    case .left: tr("Trái", "Left")
    case .right: tr("Phải", "Right")
    }
  }
}
