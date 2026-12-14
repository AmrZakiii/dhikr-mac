import AppKit
import Combine
import SwiftUI

// OWNER: H3. Application entry point with MenuBarExtra(.window) and shared AppEnvironment from AppDelegate.
#if !SNAPSHOT
@main
#endif
struct DhikrApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            RootEnvironmentContainer(env: appDelegate.env, settings: appDelegate.env.settings) {
                PopoverRootView()
            }
        } label: {
            MenuBarLabelView(
                env: appDelegate.env,
                coordinator: appDelegate.env.coordinator,
                settings: appDelegate.env.settings,
                notifications: appDelegate.env.notifications
            )
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class MenuBarTicker: ObservableObject {
    @Published var tick = Date()

    private var timer: Timer?
    private var cancellable: AnyCancellable?
    private let interval: TimeInterval

    init(settings: SettingsStore, interval: TimeInterval) {
        self.interval = interval
        cancellable = settings.$displayMode
            .removeDuplicates()
            .sink { [weak self] mode in
                self?.updateTimer(for: mode)
            }
    }

    deinit {
        timer?.invalidate()
    }

    private func updateTimer(for mode: MenuBarDisplay) {
        if mode == .countdown {
            guard timer == nil else { return }
            let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.tick = Date()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            timer?.invalidate()
            timer = nil
        }
    }
}

@MainActor
private struct MenuBarLabelView: View {
    @ObservedObject var env: AppEnvironment
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService
    @StateObject private var ticker: MenuBarTicker

    init(
        env: AppEnvironment,
        coordinator: SessionCoordinator,
        settings: SettingsStore,
        notifications: NotificationService
    ) {
        self.env = env
        self.coordinator = coordinator
        self.settings = settings
        self.notifications = notifications
        _ticker = StateObject(
            wrappedValue: MenuBarTicker(
                settings: settings,
                interval: Self.countdownRefreshInterval(for: env)
            )
        )
    }

    var body: some View {
        let _ = ticker.tick
        let now = env.now()
        let text = modeText(now: now, nextReminderDate: coordinator.nextReminderDate)
        let image = MenuBarLabelRenderer.render(
            progress: sessionProgress,
            paused: isPaused,
            denied: notifications.authorization == .denied,
            text: text
        )

        Image(nsImage: image)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityDescription(text: text))
    }

    private static func countdownRefreshInterval(for env: AppEnvironment) -> TimeInterval {
        #if DEBUG
        if env.isDemoMode && env.demoSpeed > 1.0 {
            return max(1.0, 30.0 / env.demoSpeed)
        }
        #endif
        return 30.0
    }

    private var isPaused: Bool {
        coordinator.state?.session.state == .paused
    }

    private var sessionProgress: Double? {
        guard let state = coordinator.state else { return nil }
        switch state.session.state {
        case .active, .paused:
            let target = coordinator.engine.totalTarget(in: state)
            guard target > 0 else { return nil }
            let completed = coordinator.engine.totalCompleted(in: state)
            return Double(completed) / Double(target)
        case .completed:
            return 1.0
        case .ended, .timeExpired:
            return nil
        }
    }

    private func modeText(now: Date, nextReminderDate: Date?) -> String? {
        switch settings.displayMode {
        case .iconOnly:
            return nil
        case .progress:
            guard let state = coordinator.state else { return nil }
            switch state.session.state {
            case .active, .paused, .completed:
                let completed = coordinator.engine.totalCompleted(in: state)
                let target = coordinator.engine.totalTarget(in: state)
                return "\(completed)/\(target)"
            case .ended, .timeExpired:
                return nil
            }
        case .countdown:
            guard let nextReminderDate else { return nil }
            return Fmt.menuBarCountdown(to: nextReminderDate, now: now)
        }
    }

    private func accessibilityDescription(text: String?) -> String {
        var parts = [L10n.t("app.name", "Common")]
        if isPaused {
            parts.append(L10n.t("menubar.status.paused", "Common"))
        }
        if notifications.authorization == .denied {
            parts.append(L10n.t("menubar.status.notifications_denied", "Common"))
        }
        if let text {
            parts.append(text)
        }
        return parts.joined(separator: ", ")
    }
}
