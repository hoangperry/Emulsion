import SwiftUI

struct Inspector: View {
  @Bindable var studio: Studio

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 13) {
        frameInfo
        Divider()
        VStack(alignment: .leading, spacing: 9) {
          heading(tr("Chuyển đổi phim", "Film Conversion"))
          FilmInputControls(adjust: $studio.adjust)
          if studio.initialAdjust.negative && studio.installedFormat.is35mm { borderControls }
          if studio.mode == 0 { whiteFrameControls }
          BalanceControls(studio: studio)
        }
        Divider()
        adjustments
        Divider()
        VStack(alignment: .leading, spacing: 11) {
          heading(tr("Tinh chỉnh", "Fine Adjustments"))
          ToneControls(adjust: $studio.adjust)
          DisclosureGroup(tr("Vùng cắt", "Crop")) { crop }
          Toggle(tr("Giảm đốm bụi", "Reduce Dust Spots"), isOn: $studio.adjust.dust)
        }
        Divider()
        actions
      }
      .font(.system(size: 12))
      .controlSize(.small)
      .padding(.horizontal, 17)
      .padding(.vertical, 15)
    }
  }

  private var whiteFrameControls: some View {
    let enabled = studio.adjust.whiteFrame == true
    return HStack {
      Toggle(
        tr("Viền trắng SP-3000", "SP-3000 White Frame"),
        isOn: Binding(
          get: { studio.adjust.whiteFrame == true },
          set: { studio.adjust.whiteFrame = $0 ? true : nil })
      )
      .help(
        tr(
          "Thêm viền trắng quanh ảnh xem trước và ảnh JPEG hoặc TIFF xuất riêng.",
          "Add a white frame to the image preview and individual JPEG or TIFF exports."))
      Spacer(minLength: 3)
      if studio.selectedIndices.contains(where: {
        studio.edits.indices.contains($0) && (studio.edits[$0].whiteFrame == true) != enabled
      }) {
        Button(tr("Đồng bộ", "Sync")) { studio.syncWhiteFrames() }
          .help(
            tr(
              "Áp dụng tùy chọn viền trắng cho các khung đã chọn.",
              "Apply this white frame setting to all checked photos."))
      }
    }
  }

  @ViewBuilder private var borderControls: some View {
    if let strip = studio.strip, studio.frames.indices.contains(studio.index) {
      let enabled = studio.adjust.fullBorder == true
      let checked = studio.selectedIndices
      HStack {
        Toggle(
          tr("Giữ cả viền phim", "Keep Full Film Border"),
          isOn: Binding(
            get: { studio.adjust.fullBorder == true },
            set: { studio.adjust.fullBorder = $0 ? true : nil }))
        Spacer(minLength: 3)
        if checked.contains(where: { (studio.edits[$0].fullBorder == true) != enabled }) {
          Button(tr("Đồng bộ", "Sync")) {
            studio.start(tr("Đang cập nhật viền", "Updating borders")) {
              try await studio.syncBorders(enabled, indices: checked)
            }
          }
          .help(
            tr(
              "Dùng cùng tùy chọn viền cho các khung đã chọn.",
              "Use this border setting for all checked frames."))
        }
      }
      if enabled {
        let border = FilmBorder(strip, frame: studio.frames[studio.index], edit: studio.adjust)
        if border.verified {
          Label(
            tr(
              "Đo màu và độ nét trong vùng ảnh.",
              "Color and focus use only the picture."), systemImage: "viewfinder"
          )
          .foregroundStyle(.secondary).font(.caption)
          .fixedSize(horizontal: false, vertical: true)
        } else {
          warning(
            tr(
              "Chưa thấy đủ hai hàng lỗ. Giữ vùng cắt và đo màu ở giữa.",
              "Both rows of holes couldn’t be verified. Keeping the crop and sampling its center."))
        }
      }
    }
  }

  private func heading(_ title: String) -> some View {
    Text(title.uppercased()).tracking(1.35)
      .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
      .accessibilityAddTraits(.isHeader)
  }

  private var frameInfo: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 9) {
        let number = String(format: "%02d / %02d", studio.index + 1, studio.frames.count)
        Text(tr("KHUNG  \(number)", "FRAME  \(number)")).tracking(0.9)
          .font(.system(size: 11, weight: .semibold).monospacedDigit())
          .foregroundStyle(amber).accessibilityAddTraits(.isHeader)
        Spacer(minLength: 0)
        batchToggle
        Divider().frame(height: 14)
        let flip = tr("Lật ngang", "Flip Horizontally")
        Toggle(isOn: $studio.adjust.mirrored) {
          Image(systemName: "arrow.left.and.right.righttriangle.left.righttriangle.right")
            .frame(width: 21, height: 22)
            .foregroundStyle(studio.adjust.mirrored ? amber : .primary)
        }
        .toggleStyle(.button).buttonStyle(.plain).help(flip).accessibilityLabel(flip)
        let rotate = tr("Xoay phải 90°", "Rotate 90° Clockwise")
        Button {
          studio.adjust.turns = (studio.adjust.turns + 1) % 4
        } label: {
          Image(systemName: "rotate.right").frame(width: 21, height: 22)
        }
        .buttonStyle(.plain).help(rotate).accessibilityLabel(rotate)
      }
      Text(studio.dimensions).font(.system(size: 11, design: .monospaced))
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      if studio.frames.indices.contains(studio.index), studio.frames[studio.index].partial {
        warning(tr("Khung có thể thiếu mép", "This frame may be incomplete."))
      }
      if let message = studio.strip?.scanWarning { warning(message) }
      LevelsGraph(data: studio.histogram)
    }
  }

  private var batchToggle: some View {
    let label = tr("Chọn xuất hàng loạt", "Include in Batch Export")
    let included = Binding(
      get: { studio.included.indices.contains(studio.index) && studio.included[studio.index] },
      set: { selected in
        guard studio.included.indices.contains(studio.index) else { return }
        studio.included[studio.index] = selected
      })
    return Toggle(tr("Chọn xuất", "Batch"), isOn: included)
      .help(label).accessibilityLabel(label)
  }

  private func warning(_ message: String) -> some View {
    Label(message, systemImage: "exclamationmark.triangle")
      .font(.caption).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
  }

  private var adjustments: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        heading(tr("Sáng và màu", "Tone & Color"))
        Spacer()
        Picker(tr("Vùng", "Range"), selection: $studio.adjust.zone) {
          Text(tr("Toàn ảnh", "Whole Image")).tag(0)
          Text(tr("Tối", "Shadows")).tag(1)
          Text(tr("Trung gian", "Midtones")).tag(2)
          Text(tr("Sáng", "Highlights")).tag(3)
        }.labelsHidden().frame(width: 122)
      }
      if studio.mode == 1 || studio.mode == 2 {
        AdjustmentSlider(
          tr("Bước so sánh", "Comparison Step"), $studio.step, 0.02...0.4, reset: 0.12)
      }
      AdjustmentSlider(tr("Phơi sáng", "Exposure"), $studio.adjust.exposure, -3...3, reset: 0)
      AdjustmentSlider(tr("Tương phản", "Contrast"), $studio.adjust.contrast, 0.2...2, reset: 1)
      if !studio.adjust.monochrome {
        AdjustmentSlider(tr("Bão hòa", "Saturation"), $studio.adjust.saturation, 0...2, reset: 1)
        Divider().padding(.vertical, 2)
        AdjustmentSlider(tr("Đỏ / Cyan", "Red / Cyan"), $studio.adjust.cyan, -1...1, reset: 0)
        AdjustmentSlider(
          tr("Lục / Magenta", "Green / Magenta"), $studio.adjust.magenta, -1...1, reset: 0)
        AdjustmentSlider(tr("Lam / Vàng", "Blue / Yellow"), $studio.adjust.yellow, -1...1, reset: 0)
      }
    }
  }

  private var actions: some View {
    VStack(alignment: .leading, spacing: 9) {
      Button {
        studio.start(tr("Đang áp dụng màu cho cả dải", "Applying color to the entire strip")) {
          try await studio.syncColors()
        }
      } label: {
        Label(tr("Áp dụng màu cho cả dải", "Apply Color to Entire Strip"), systemImage: "film")
          .frame(maxWidth: .infinity)
      }
      Button {
        studio.adjust = Adjust(
          negative: studio.adjust.negative, autoColor: studio.adjust.autoColor,
          fullBorder: studio.adjust.fullBorder, whiteFrame: studio.adjust.whiteFrame)
      } label: {
        Label(
          tr("Đặt lại màu và chiều ảnh", "Reset Color and Orientation"),
          systemImage: "arrow.counterclockwise"
        )
        .frame(maxWidth: .infinity)
      }
      Group {
        if !studio.timing.isEmpty { Text(studio.timing) }
        Text(tr("sRGB  ·  Màu ước tính, chưa hiệu chuẩn", "sRGB  ·  Estimated color, uncalibrated"))
      }
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private var crop: some View {
    if let strip = studio.strip, studio.frames.indices.contains(studio.index) {
      let index = studio.index
      let rect = studio.frames[index].rect
      let edges = [rect.minX, rect.minY, rect.maxX, rect.maxY]
      let lower = [0, 0, rect.minX + 1, rect.minY + 1]
      let upper = [
        rect.maxX - 1, rect.maxY - 1, CGFloat(strip.image.width), CGFloat(strip.image.height),
      ]
      let labels = [
        tr("Trái", "Left"), tr("Trên", "Top"), tr("Phải", "Right"), tr("Dưới", "Bottom"),
      ]
      VStack(spacing: 9) {
        ForEach(edges.indices, id: \.self) { edge in
          if upper[edge] > lower[edge] {
            let value = Binding<Double>(
              get: { Double(edges[edge]) },
              set: { candidate in
                guard studio.index == index, studio.frames.indices.contains(index) else { return }
                var next = edges
                next[edge] = min(upper[edge], max(lower[edge], CGFloat(candidate.rounded())))
                studio.frames[index].rect = CGRect(
                  x: next[0], y: next[1], width: next[2] - next[0], height: next[3] - next[1])
              })
            AdjustmentSlider(
              labels[edge], value, Double(lower[edge])...Double(upper[edge]), digits: 0)
          }
        }
      }.padding(.top, 8)
    }
  }
}

struct AdjustmentSlider: View {
  let title: String
  @Binding var value: Double
  let range: ClosedRange<Double>
  let reset: Double?
  let digits: Int

  init(
    _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, reset: Double? = nil,
    digits: Int = 2
  ) {
    self.title = title
    _value = value
    self.range = range
    self.reset = reset
    self.digits = digits
  }

  var body: some View {
    let changed = reset != nil && value != reset
    let number = Text(value, format: .number.grouping(.never).precision(.fractionLength(digits)))
      .font(.system(size: 11, weight: .medium, design: .monospaced))
    HStack(spacing: 5) {
      Text(title).frame(width: 98, alignment: .leading)
      Slider(value: $value, in: range) { Text(title) }
        .labelsHidden().tint(changed ? amber : Color(white: 0.64))
        .accessibilityValue(number)
      HStack(spacing: 0) {
        if let reset, changed {
          let label = tr("Đặt lại \(title)", "Reset \(title)")
          Button {
            value = reset
          } label: {
            HStack(spacing: 3) {
              Image(systemName: "arrow.counterclockwise").font(.system(size: 9))
              number
            }.foregroundStyle(amber).contentShape(Rectangle())
          }
          .buttonStyle(.plain).help(label).accessibilityLabel(label).accessibilityValue(number)
        } else {
          number.foregroundStyle(.secondary)
        }
      }
      .frame(width: 50, alignment: .trailing)
    }
    .frame(minHeight: 20)
  }
}
