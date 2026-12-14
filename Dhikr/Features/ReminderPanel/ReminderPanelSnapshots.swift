#if SNAPSHOT
import SwiftUI

private final class ReminderPanelSnapshotClock: Clock {
    var current: Date
    init(_ date: Date) { self.current = date }
    func now() -> Date { current }
}

@MainActor
private func makePendingReminderPanelEnv(lang: AppLanguage) -> AppEnvironment {
    let repo = InMemoryRepository()
    let defaults = UserDefaults(suiteName: "dhikr.snapshot.reminderPanel.\(UUID().uuidString)")!
    let settings = SettingsStore(defaults: defaults)
    settings.language = lang
    L10n.language = lang

    let clock = ReminderPanelSnapshotClock(snapshotNow.addingTimeInterval(-600))
    let coordinator = SessionCoordinator(
        repository: repo,
        notifier: SnapNotifier(),
        wake: SnapWake(),
        clock: clock,
        settings: { settings.coordinatorSettings },
        heartbeatStore: SnapHeartbeat()
    )
    let notifications = NotificationService()
    notifications.authorization = .authorized
    let env = AppEnvironment(
        coordinator: coordinator,
        repository: repo,
        settings: settings,
        notifications: notifications,
        loginItem: LoginItemService()
    )

    try? coordinator.start(plan: env.defaultPlan(), allowFrequent: false)
    if let firstTarget = coordinator.state?.session.targets.first {
        coordinator.logManual(targetId: firstTarget.id, count: 40)
    }
    clock.current = snapshotNow
    coordinator.handleWake()
    return env
}

@MainActor func registerReminderPanelSnapshots() {
    SnapshotRegistry.add("reminder-panel", size: CGSize(width: 320, height: 320)) { env in
        let pendingEnv = makePendingReminderPanelEnv(lang: env.settings.language)
        return AnyView(ReminderPanelView().environmentObject(pendingEnv))
    }
}
#endif
