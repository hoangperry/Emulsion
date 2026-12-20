import SwiftUI

struct ScanControls: View {
  @Bindable var studio: Studio

  var body: some View {
    let area = studio.scanArea(for: studio.region)
    let fits = ScanArea.fits(area, dpi: studio.dpi, mount: studio.mount)
    return VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          VStack(alignment: .leading, spacing: 8) {
            heading("01", tr("XEM TRƯỚC", "PREVIEW"), active: studio.board == nil && !fits)
            Picker(tr("Xem trước", "Preview"), selection: $studio.previewDPI) {
              Text(tr("Nhanh · 75", "Quick · 75")).tag(75)
              Text(tr("Chi tiết · 150", "Detailed · 150")).tag(150)
            }.labelsHidden().pickerStyle(.segmented)
            Button {
              studio.capture(preview: true)
            } label: {
              Label(tr("Quét xem trước", "Scan Preview"), systemImage: "viewfinder")
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(studio.board == nil && !fits ? amber : Color(white: 0.24))
          }
          Divider()
          regionControls
          Divider()
          captureControls(fits: fits)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
      }
      .scrollBounceBehavior(.basedOnSize)
      captureActions(fits: fits, area: area)
    }
  }

  private func heading(_ number: String, _ title: String, active: Bool) -> some View {
    HStack(spacing: 9) {
      Text(number).font(.caption.monospaced().weight(.semibold))
        .foregroundStyle(active ? amber : Color.secondary)
      Text(title).font(.caption.weight(.semibold)).tracking(1.2)
    }
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }

  private var regionControls: some View {
    let count = studio.candidates.count
    let area = studio.scanArea(for: studio.region)
    return VStack(alignment: .leading, spacing: 7) {
      heading(
        "02", tr("VÙNG PHIM", "SCAN AREA"), active: studio.board != nil && studio.region.isEmpty)
      FullBorderToggle(studio: studio)
      if count > 0 {
        Menu(tr("Vùng tự nhận · \(count) dải", "Detected Strips · \(count)")) {
          ForEach(studio.candidates.indices, id: \.self) { i in
            Button(tr("Dải \(i+1)", "Strip \(i+1)")) { studio.region = studio.candidates[i] }
          }
        }
      }
      if !area.isEmpty {
        Text(
          String(
            format: "x %.1f   y %.1f   ·   %.1f × %.1f mm", area.minX, area.minY,
            area.width, area.height)
        )
        .font(.callout.monospaced())
      }
      HStack(spacing: 8) {
        Button(tr("Nhớ vùng", "Save Area")) { studio.rememberArea() }
          .disabled(!studio.mount.contains(studio.region))
        Button(tr("Dùng vùng đã lưu", "Use Saved Area")) {
          if let old = studio.remembered { studio.region = old }
        }.disabled(studio.remembered == nil)
      }
      Text(
        tr(
          "Kéo trên ảnh xem trước để sửa vùng. Chỉ dùng vùng đã lưu khi phim chưa dịch chuyển.",
          "Drag on the preview to adjust the area. Reuse the saved area only if the film hasn’t moved."
        )
      )
      .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func captureControls(fits: Bool) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      heading("03", tr("QUÉT RGB 48-BIT", "48-BIT RGB SCAN"), active: fits)
      LabeledContent(tr("Độ phân giải", "Resolution")) {
        Picker(tr("Độ phân giải", "Resolution"), selection: $studio.dpi) {
          ForEach([600, 1200, 2400, 3200], id: \.self) { Text("\($0) dpi").tag($0) }
        }.labelsHidden().frame(width: 174)
      }
      LabeledContent(tr("Độ sáng TIFF", "TIFF Brightness")) {
        Picker(
          tr("Độ sáng máy khi quét TIFF", "Scanner Brightness for TIFF"),
          selection: $studio.scanBrightness
        ) {
          Text(tr("Gốc", "Default")).tag(0)
          Text("−1").tag(-1)
          Text("−2").tag(-2)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 174)
      }
      .help(
        tr(
          "Chỉ áp dụng khi quét TIFF. Thử giảm một nấc nếu nền phim bị bão hòa.",
          "Applies to TIFF scans only. Reduce by one step if the film base clips."))
    }
  }

  private var pairButton: some View {
    let levels = "\(studio.scanBrightness) / \(ScanPair.alternate(studio.scanBrightness))"
    return Menu(tr("Quét nhiều lượt…", "Multi-Pass…")) {
      Button(tr("Hai độ sáng", "Two Brightness Levels") + " · " + levels) {
        studio.capturePair()
      }
      Divider()
      Button(tr("RGB + IR · Thử nghiệm", "RGB + IR · Experimental")) {
        studio.capturePair(mode: .infrared)
      }.disabled(studio.mount == .glass)
      Button("2 RGB + IR · " + levels) {
        studio.capturePair(mode: .combined)
      }.disabled(studio.mount == .glass)
      if studio.mount == .glass {
        Text(tr("IR cần khay hoặc ANR nâng", "IR requires a holder or raised ANR"))
      }
    }
  }

  private func captureActions(fits: Bool, area: CGRect) -> some View {
    VStack(spacing: 10) {
      if studio.scanBrightness == -2 {
        Text(
          tr(
            "Mức −2 có thể mất chi tiết ở vùng phim đậm. Nên thử −1 trước.",
            "At −2, dense areas may lose detail. Try −1 first.")
        ).font(.callout).foregroundStyle(amber).fixedSize(horizontal: false, vertical: true)
      }
      if !studio.region.isEmpty && !fits {
        Text(tr("Thu nhỏ vùng hoặc giảm dpi.", "Reduce the area or resolution."))
          .font(.callout).foregroundStyle(amber)
      } else if fits {
        let megapixels =
          area.width * area.height * pow(Double(studio.dpi) / 25.4, 2) / 1_000_000
        Text(String(format: "≈ %.1f MP   ·   %.0f MB", megapixels, megapixels * 6))
          .font(.caption.monospaced()).foregroundStyle(.secondary)
      }
      pairButton.disabled(!fits)
      HStack {
        Button {
          studio.capture(preview: false)
        } label: {
          Text(tr("Quét TIFF", "Scan TIFF")).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).disabled(!fits)
        let count = studio.candidates.count
        if count > 1 {
          Button(tr("Quét \(count) dải tự nhận", "Scan \(count) Detected Strips")) {
            studio.capture(preview: false, batch: true)
          }
          .disabled(
            !studio.candidates.allSatisfy {
              ScanArea.fits(studio.scanArea(for: $0), dpi: studio.dpi, mount: studio.mount)
            }
          )
          .help(
            tr(
              "Lưu từng TIFF riêng, mở dải đầu tiên. Không dùng vùng kéo tay.",
              "Save each detected strip separately and open the first. Ignore the manual selection."
            ))
        }
      }.controlSize(.large)
    }
    .padding(.horizontal, 20).padding(.top, 6).padding(.bottom, 15)
  }
}

struct FullBorderToggle: View {
  @Bindable var studio: Studio

  var body: some View {
    Toggle(
      tr("Quét cả viền phim 35 mm", "Include 35 mm film edges"), isOn: $studio.scanFullBorder
    )
    .disabled(studio.mount == .holder)
    .help(
      tr(
        "Căn giữa khung để giữ cả hai hàng lỗ và chữ trên viền phim.",
        "Center the frame to include both rows of perforations and the edge markings."))
    if studio.mount == .holder {
      Text(FullBorderScan.holderHint)
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }
}
