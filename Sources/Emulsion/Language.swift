import Foundation

enum AppLanguage: String, CaseIterable, Sendable {
  case system
  case english = "en"
  case vietnamese = "vi"

  static let key = "emulsion.language"

  static func preference(in defaults: UserDefaults = .standard) -> Self {
    defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .system
  }

  func resolved(_ languages: [String] = Locale.preferredLanguages) -> Self {
    guard self == .system else { return self }
    let primary = languages.first?.lowercased().split { $0 == "-" || $0 == "_" }.first
    return primary == "vi" ? .vietnamese : .english
  }

  var label: String {
    switch self {
    case .system: tr("Theo hệ thống", "System Default")
    case .english: "English"
    case .vietnamese: "Tiếng Việt"
    }
  }
}

func tr(_ vietnamese: String, _ english: String) -> String {
  AppLanguage.preference().resolved() == .vietnamese ? vietnamese : english
}
