import SwiftUI

struct LibraryEditor: View {
  @State var roll: LibraryRoll
  let creating: Bool
  let studio: Studio
  let save: (LibraryRoll) async throws -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var includeCurrent = true
  @State private var saving = false
  @State private var problem: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text(creating ? tr("Cuộn mới", "New Roll") : tr("Thông tin cuộn", "Edit Roll"))
        .font(.title2.weight(.semibold))
      Form {
        TextField(tr("Tên cuộn", "Roll name"), text: $roll.name)
        TextField(tr("Loại phim", "Film stock"), text: $roll.stock)
        TextField(tr("Ngày chụp", "Date shot"), text: $roll.date, prompt: Text("YYYY-MM-DD"))
        TextField(tr("Máy ảnh", "Camera"), text: $roll.camera)
        TextField(tr("Ống kính", "Lens"), text: $roll.lens)
        TextField("ISO", text: $roll.iso)
        TextField(tr("Lab tráng phim", "Processing lab"), text: $roll.lab)
      }.textFieldStyle(.roundedBorder)
      Text(hint).font(.callout).foregroundStyle(roll.validFields ? Color.secondary : amber)
      if creating, let source = studio.source {
        Toggle(tr("Thêm dải hiện tại", "Add Current Strip"), isOn: $includeCurrent)
        Text(source.lastPathComponent).lineLimit(1).truncationMode(.middle).foregroundStyle(
          .secondary)
      }
      if let problem { Text(problem).foregroundStyle(amber) }
      HStack {
        Spacer()
        Button(tr("Hủy", "Cancel")) { dismiss() }.keyboardShortcut(.cancelAction)
        Button(tr("Lưu", "Save")) { commit() }
          .keyboardShortcut(.defaultAction).disabled(!roll.validFields)
      }
    }
    .padding(24).frame(width: 430)
    .disabled(saving).interactiveDismissDisabled()
  }

  private var hint: String {
    if !roll.validDate {
      return tr("Nhập ngày hợp lệ theo dạng YYYY-MM-DD.", "Enter a valid date as YYYY-MM-DD.")
    }
    if !roll.validISO {
      return tr(
        "ISO phải là số nguyên từ 1 đến 9.999.999.",
        "ISO must be a whole number from 1 to 9,999,999.")
    }
    return tr(
      "Chỉ bắt buộc tên cuộn. Mỗi mục tối đa 80 ký tự.",
      "Only the roll name is required. Use up to 80 characters per field.")
  }

  private func commit() {
    guard !saving else { return }
    saving = true
    Task {
      defer { saving = false }
      do {
        var updated = roll
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if creating && includeCurrent && studio.source != nil {
          updated.save(try await LibraryStrip(studio))
        }
        try await save(updated)
        dismiss()
      } catch {
        problem = error.localizedDescription
      }
    }
  }
}
