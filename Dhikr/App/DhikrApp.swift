import SwiftUI

// OWNER: H3. Scaffold by lead — wire real services, delegate, menu bar label, windows.
#if !SNAPSHOT
@main
#endif
struct DhikrApp: App {
    @StateObject private var env: AppEnvironment = {
        let repo = JSONFileRepository()
        let notifications = NotificationService()
        let settings = SettingsStore()
        final class NoWake: WakeScheduling { func scheduleWake(at date: Date?) {} }
        let coordinator = SessionCoordinator(engine: SessionEngine(), repository: repo, notifier: notifications,
                                             wake: NoWake(), clock: SystemClock(),
                                             settings: { settings.coordinatorSettings },
                                             heartbeatStore: UserDefaultsHeartbeatStore())
        return AppEnvironment(coordinator: coordinator, repository: repo, settings: settings,
                              notifications: notifications, loginItem: LoginItemService())
    }()

    var body: some Scene {
        MenuBarExtra {
            PopoverRootView().environmentObject(env)
        } label: {
            Image(nsImage: MenuBarIcon.image(progress: nil))
        }
        .menuBarExtraStyle(.window)

        Window("ذِكْر", id: "main") { MainWindowView().environmentObject(env) }
        Window("ذِكْر", id: "onboarding") { OnboardingView().environmentObject(env) }
    }
}
