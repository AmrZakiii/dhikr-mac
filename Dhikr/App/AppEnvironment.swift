import SwiftUI
import AppKit

// OWNER: H3. Scaffold by lead — API fixed by docs/CONTRACT.md; complete the bodies.
enum MainTab: String, CaseIterable, Hashable { case plan, history, presets, settings }

@MainActor
final class AppEnvironment: ObservableObject {
    let coordinator: SessionCoordinator
    let repository: DhikrRepository
    let settings: SettingsStore
    let notifications: NotificationService
    let loginItem: LoginItemService

    @Published var mainTab: MainTab = .plan
    @Published var phrases: [Phrase] = []
    @Published var presets: [Preset] = []
    @Published var routine: Routine?
    @Published var routineOffer: RoutineDecision = .none

    init(coordinator: SessionCoordinator, repository: DhikrRepository, settings: SettingsStore,
         notifications: NotificationService, loginItem: LoginItemService) {
        self.coordinator = coordinator; self.repository = repository; self.settings = settings
        self.notifications = notifications; self.loginItem = loginItem
        phrases = (try? repository.loadPhrases()) ?? []
        presets = (try? repository.loadPresets()) ?? []
        routine = try? repository.loadRoutine()
    }

    func openMain(_ tab: MainTab) { mainTab = tab }
    func openOnboarding() {}
    func quit() { coordinator.prepareForQuit(); NSApp.terminate(nil) }

    func savePhrases(_ p: [Phrase]) { try? repository.savePhrases(p); phrases = p }
    func addCustomPhrase(textAr: String, textEn: String?) throws -> Phrase {
        let text = textAr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw PlanError.emptyPhrase }
        let p = Phrase(textAr: text, textEn: textEn, isCustom: true, sortOrder: (phrases.map(\.sortOrder).max() ?? -1) + 1, createdAt: Date())
        savePhrases(phrases + [p]); return p
    }
    func deletePhrase(id: UUID) { savePhrases(phrases.filter { !($0.id == id && $0.isCustom) }) }
    func savePreset(_ p: Preset) { try? repository.savePreset(p); presets = (try? repository.loadPresets()) ?? presets }
    func deletePreset(id: UUID) { try? repository.deletePreset(id: id); presets = (try? repository.loadPresets()) ?? presets }
    func duplicatePreset(id: UUID) {}
    func saveRoutine(_ r: Routine?) { try? repository.saveRoutine(r); routine = r }
    func defaultPlan() -> Plan {
        settings.lastPlan ?? Plan(entries: phrases.sorted { $0.sortOrder < $1.sortOrder }.map { phrase in
            PlanEntry(phraseId: phrase.id, phraseSnapshot: phrase.textAr,
                      target: SeedPhrases.all.first(where: { $0.ar == phrase.textAr })?.defaultTarget ?? 0) },
                      durationSeconds: 8 * 3600, batchSize: 10, mode: .smartMix)
    }
    func rememberLastPlan(_ p: Plan) { settings.lastPlan = p }
    func resetAllData() throws { try repository.deleteAllData() }
    func displayName(ofPreset p: Preset) -> String {
        ["morning", "work", "evening"].contains(p.name) ? L10n.t("preset.\(p.name)") : p.name
    }
}
