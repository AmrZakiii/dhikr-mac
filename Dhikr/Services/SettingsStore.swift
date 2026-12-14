import SwiftUI

// OWNER: H3. Scaffold by lead (complete & keep API).
enum AppLanguage: String, CaseIterable, Codable { case ar, en }
enum AppAppearance: String, CaseIterable, Codable { case system, light, dark }
enum MenuBarDisplay: String, CaseIterable, Codable { case iconOnly, progress, countdown }

@MainActor
final class SettingsStore: ObservableObject {
    private let defaults: UserDefaults
    private let prefix = "dhikr.settings."

    @Published var language: AppLanguage {
        didSet {
            L10n.language = language
            set(language.rawValue, "language")
        }
    }
    @Published var appearance: AppAppearance { didSet { set(appearance.rawValue, "appearance") } }
    @Published var displayMode: MenuBarDisplay { didSet { set(displayMode.rawValue, "displayMode") } }
    @Published var silent: Bool { didSet { set(silent, "silent") } }
    @Published var snoozeMinutes: Int { didSet { set(snoozeMinutes, "snoozeMinutes") } }
    @Published var autoPause: Bool { didSet { set(autoPause, "autoPause") } }
    @Published var quietHoursEnabled: Bool { didSet { set(quietHoursEnabled, "quietHoursEnabled") } }
    @Published var quietStartMinutes: Int { didSet { set(quietStartMinutes, "quietStartMinutes") } }
    @Published var quietEndMinutes: Int { didSet { set(quietEndMinutes, "quietEndMinutes") } }
    @Published var onboardingComplete: Bool { didSet { set(onboardingComplete, "onboardingComplete") } }
    @Published var doneShortcutEnabled: Bool { didSet { set(doneShortcutEnabled, "doneShortcutEnabled") } }
    @Published var reminderPopupEnabled: Bool { didSet { set(reminderPopupEnabled, "reminderPopupEnabled") } }
    @Published var lastPlan: Plan? {
        didSet { defaults.set(lastPlan.flatMap { try? JSONEncoder().encode($0) }, forKey: prefix + "lastPlan") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let p = prefix
        let loadedLanguage = AppLanguage(rawValue: defaults.string(forKey: p + "language") ?? "") ?? .ar
        language = loadedLanguage
        L10n.language = loadedLanguage
        appearance = AppAppearance(rawValue: defaults.string(forKey: p + "appearance") ?? "") ?? .system
        displayMode = MenuBarDisplay(rawValue: defaults.string(forKey: p + "displayMode") ?? "") ?? .iconOnly
        silent = defaults.object(forKey: p + "silent") as? Bool ?? false
        let snooze = defaults.object(forKey: p + "snoozeMinutes") as? Int ?? 5
        snoozeMinutes = [5, 15, 30].contains(snooze) ? snooze : 5
        autoPause = defaults.object(forKey: p + "autoPause") as? Bool ?? true
        quietHoursEnabled = defaults.object(forKey: p + "quietHoursEnabled") as? Bool ?? false
        quietStartMinutes = defaults.object(forKey: p + "quietStartMinutes") as? Int ?? 22 * 60
        quietEndMinutes = defaults.object(forKey: p + "quietEndMinutes") as? Int ?? 6 * 60
        onboardingComplete = defaults.object(forKey: p + "onboardingComplete") as? Bool ?? false
        doneShortcutEnabled = defaults.object(forKey: p + "doneShortcutEnabled") as? Bool ?? true
        reminderPopupEnabled = defaults.object(forKey: p + "reminderPopupEnabled") as? Bool ?? true
        lastPlan = defaults.data(forKey: p + "lastPlan").flatMap { try? JSONDecoder().decode(Plan.self, from: $0) }
    }

    private func set(_ value: Any, _ key: String) { defaults.set(value, forKey: prefix + key) }

    var layoutDirection: LayoutDirection { language == .ar ? .rightToLeft : .leftToRight }
    var locale: Locale { Locale(identifier: language == .ar ? "ar" : "en") }
    var colorScheme: ColorScheme? {
        switch appearance { case .system: nil; case .light: .light; case .dark: .dark }
    }
    var quietHours: QuietHours? {
        quietHoursEnabled ? QuietHours(startMinutes: quietStartMinutes, endMinutes: quietEndMinutes) : nil
    }
    var coordinatorSettings: CoordinatorSettings {
        CoordinatorSettings(silent: silent, snoozeMinutes: snoozeMinutes, autoPause: autoPause, quietHours: quietHours)
    }
}
