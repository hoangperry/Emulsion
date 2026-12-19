import Foundation
import Testing

@testable import Emulsion

struct LanguageTests {
  @MainActor @Test func replacingAnOpenImageRequiresConfirmationAndKeepsFirstRequest() {
    let studio = Studio()
    let current = URL(fileURLWithPath: "/tmp/current.tif")
    let next = URL(fileURLWithPath: "/tmp/next.tif")
    studio.source = current
    studio.openWhenReady(next)
    #expect(studio.shouldConfirmOpen)
    #expect(studio.job == nil)
    studio.openWhenReady(URL(fileURLWithPath: "/tmp/another.tif"))
    #expect(studio.pendingImage == next)
    #expect(studio.source == current)
    studio.pendingImage = nil
    #expect(!studio.shouldConfirmOpen)
    studio.job?.cancel()
  }

  @MainActor @Test func finderOpenDuringModalProtectsUnsavedEdits() {
    let studio = Studio()
    let image = URL(fileURLWithPath: "/tmp/next.tif")
    studio.panel = .profile
    studio.openWhenReady(image)
    #expect(studio.job == nil)
    #expect(studio.pendingImage == image)
    #expect(!studio.shouldConfirmOpen)
    studio.panel = nil
    studio.scanning = true
    #expect(!studio.shouldConfirmOpen)
    studio.scanning = false
    #expect(studio.shouldConfirmOpen)
    studio.pendingImage = nil
    #expect(!studio.shouldConfirmOpen)
    #expect(studio.job == nil)
  }

  @Test func defaultsToEnglishWithVietnameseSystemSupport() {
    #expect(AppLanguage.system.resolved(["vi-VN"]) == .vietnamese)
    #expect(AppLanguage.system.resolved(["VI_vn", "en-US"]) == .vietnamese)
    #expect(AppLanguage.system.resolved(["de-DE", "vi-VN"]) == .english)
    #expect(AppLanguage.system.resolved([]) == .english)
    #expect(AppLanguage.system.resolved(["violin"]) == .english)
  }

  @Test func explicitChoiceSurvivesRelaunchAndOverridesSystem() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(AppLanguage.preference(in: defaults) == .system)
    defaults.set("invalid", forKey: AppLanguage.key)
    #expect(AppLanguage.preference(in: defaults) == .system)
    for choice in [AppLanguage.vietnamese, .english] {
      defaults.set(choice.rawValue, forKey: AppLanguage.key)
      let reopened = try #require(UserDefaults(suiteName: suite))
      #expect(AppLanguage.preference(in: reopened) == choice)
      #expect(choice.resolved(["vi"]) == choice)
      #expect(choice.resolved(["en"]) == choice)
    }
    #expect(AppLanguage.vietnamese.label == "Tiếng Việt")
    #expect(AppLanguage.english.label == "English")
    #expect(!AppLanguage.system.label.isEmpty)
    let usesVietnamese = AppLanguage.preference().resolved() == .vietnamese
    #expect(tr("Ảnh", "Image") == (usesVietnamese ? "Ảnh" : "Image"))
  }
}
