import SwiftUI

struct ResumeScanButton: View {
  let studio: Studio
  @State private var reviewing = false
  @State private var forgetting = false
  @State private var confirmed = false
  private var store: ScanResumeStore { studio.scanResume }

  var body: some View {
    Group {
      if store.hasQueue {
        HStack {
          if let plan = store.queue {
            Button(tr("Tiếp tục quét…", "Resume Roll…"), systemImage: "play.circle") {
              confirmed = false
              reviewing = true
            }
            .popover(isPresented: $reviewing, arrowEdge: .top) { review(plan) }
            Text(
              "\(plan.completed.count)/\(plan.steps.count) TIFF · \(plan.format.title) · \(plan.dpi) dpi"
            )
            .font(.callout.monospacedDigit())
          } else {
            Label(
              tr("Không đọc được hàng đợi.", "Cannot read the scan queue."),
              systemImage: "exclamationmark.triangle"
            )
            .foregroundStyle(amber)
          }
          Spacer()
          Button(tr("Bỏ hàng đợi…", "Forget Queue…")) { forgetting = true }
            .alert(tr("Bỏ hàng đợi?", "Forget this scan queue?"), isPresented: $forgetting) {
              Button(tr("Hủy", "Cancel"), role: .cancel) {}
              Button(tr("Bỏ hàng đợi", "Forget Queue"), role: .destructive) {
                do {
                  try store.forget()
                  studio.error = nil
                } catch { studio.error = error.localizedDescription }
              }
            } message: {
              Text(
                tr(
                  "Giữ nguyên TIFF đã lưu. Nếu phim dịch chuyển, quét xem trước và chọn lại vùng quét.",
                  "Saved TIFFs stay in place. If the film moved, preview again and select new areas."
                ))
            }
        }
      }
    }
    .onAppear { store.refresh() }
    .onDisappear { store.clearAlignment() }
  }

  private func review(_ plan: ScanResumePlan) -> some View {
    let matching = plan.mount == studio.mount && plan.format == studio.filmFormat
    let checked = matching && store.accepts(confirmation(plan), for: plan) && studio.board != nil
    return VStack(alignment: .leading, spacing: 12) {
      Text(tr("Tiếp tục quét", "Resume Roll")).font(.headline)
      Text(plan.folder.path).font(.caption.monospaced()).textSelection(.enabled)
      Text(mountLabel(plan) + " · \(plan.format.title) · \(plan.dpi) dpi")
      if plan.isComplete {
        Text(
          tr(
            "Hoàn tất lưu và mở TIFF mà không quét lại.",
            "Finish saving and open TIFFs without rescanning."
          ))
        Button(tr("Mở TIFF", "Open TIFFs")) { resume(plan) }
      } else {
        Text(
          tr("Tệp tiếp theo", "Next file") + " · "
            + plan.steps[plan.completed.count].url.lastPathComponent
        )
        .font(.callout).lineLimit(2)
        if let image = studio.board, matching && store.alignment != nil {
          bed(image, plan: plan)
        }
        alignmentCheck(plan, checked: checked, matching: matching)
        HStack {
          Button(tr("Quét xem trước", "Scan Preview")) {
            reviewing = false
            apply(plan)
            studio.capture(preview: true)
          }
          Spacer()
          Button(tr("Quét tiếp", "Resume Scanning")) { resume(plan) }
            .buttonStyle(.borderedProminent).disabled(!checked || !confirmed)
        }
      }
    }
    .fixedSize(horizontal: false, vertical: true)
    .padding(18).frame(width: 420)
  }

  @ViewBuilder private func alignmentCheck(_ plan: ScanResumePlan, checked: Bool, matching: Bool)
    -> some View
  {
    if checked && !plan.hasReference {
      Toggle(
        tr(
          "Không có ảnh đối chiếu. Tôi đã tự kiểm tra từng vùng trên ảnh mới.",
          "No original preview. I checked every marked area on this new preview."), isOn: $confirmed
      )
    } else if checked {
      Toggle(
        plan.pair == nil
          ? tr(
            "Phim vẫn ở đúng các vùng được đánh dấu.",
            "The film still matches the marked areas.")
          : tr(
            "Tôi đã kiểm tra phim và khay vẫn thẳng hàng với lượt đầu.",
            "I verified the film and mount still align with the first pass."),
        isOn: $confirmed)
    } else {
      Text(
        store.alignment == .changed && matching
          ? tr(
            "Phim không khớp. Căn lại phim rồi quét xem trước hoặc bỏ hàng đợi.",
            "The preview differs. Realign the film and preview again or forget the queue.")
          : tr(
            "Quét xem trước để kiểm tra vị trí phim, sau đó mở lại mục Tiếp tục quét.",
            "Scan a fresh preview to check the film position, then reopen Resume Roll.")
      )
      .foregroundStyle(amber)
    }
  }

  private func mountLabel(_ plan: ScanResumePlan) -> String {
    switch plan.mount {
    case .glass: "ANR · 8×10"
    case .anr: "ANR · TU"
    case .holder: tr("Khay V850 · nấc", "V850 · notch") + " \(plan.settings.notch ?? 2)"
    }
  }

  private func bed(_ image: CGImage, plan: ScanResumePlan) -> some View {
    let factor = min(355 / Double(image.width), 220 / Double(image.height))
    let scale = factor * Double(studio.boardDPI) / 25.4
    let areas = plan.pendingAreas
    return picture(image)
      .frame(width: Double(image.width) * factor, height: Double(image.height) * factor)
      .overlay(alignment: .topLeading) {
        ZStack(alignment: .topLeading) {
          Color.clear
          ForEach(areas.indices, id: \.self) { index in
            let area = areas[index]
            Rectangle().stroke(amber, lineWidth: 1.5)
              .frame(width: area.width * scale, height: area.height * scale)
              .offset(x: area.minX * scale, y: area.minY * scale)
          }
        }
      }
      .frame(maxWidth: .infinity)
  }

  private func apply(_ plan: ScanResumePlan) {
    studio.filmFormat = plan.format
    studio.mount = plan.mount
    studio.dpi = plan.dpi
    studio.scanBrightness = plan.settings.brightness
    studio.calibrationFocus = plan.settings.focus
    studio.calibrationNotch = plan.settings.notch
    studio.scanFullBorder = plan.fullBorder
  }

  private func confirmation(_ plan: ScanResumePlan) -> ScanResumeStore.Confirmation {
    if plan.pair != nil { return .aligned }
    return plan.hasReference ? .stationary : .manual
  }

  private func resume(_ plan: ScanResumePlan) {
    reviewing = false
    apply(plan)
    studio.startScan(plan, confirmation: confirmation(plan))
  }
}
