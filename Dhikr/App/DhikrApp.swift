import AppKit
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

private struct MenuBarLabelView: View {
    @ObservedObject var env: AppEnvironment
    @ObservedObject var coordinator: SessionCoordinator
    @ObservedObject var settings: SettingsStore
    @ObservedObject var notifications: NotificationService

    var body: some View {
        Group {
            if settings.displayMode == .countdown, let nextDate = coordinator.nextReminderDate {
                TimelineView(.periodic(from: Date(), by: countdownRefreshInterval)) { _ in
                    labelContent(now: env.now(), nextReminderDate: nextDate)
                }
            } else {
                labelContent(now: env.now(), nextReminderDate: coordinator.nextReminderDate)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityDescription)
    }

    private var countdownRefreshInterval: TimeInterval {
        #if DEBUG
        if env.isDemoMode && env.demoSpeed > 1.0 {
            return max(1.0, 30.0 / env.demoSpeed)
        }
        #endif
        return 30.0
    }

    @ViewBuilder
    private func labelContent(now: Date, nextReminderDate: Date?) -> some View {
        HStack(spacing: 4) {
            Image(nsImage: iconImage)

            if isPaused {
                Image(systemName: "pause.fill")
                    .font(.system(size: 8.5, weight: .bold))
            }

            if notifications.authorization == .denied {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 9.5, weight: .semibold))
            }

            if let text = modeText(now: now, nextReminderDate: nextReminderDate) {
                Text(text)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
            }
        }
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

    private var iconImage: NSImage {
        let base = MenuBarIcon.image(progress: sessionProgress)
        guard isPaused else { return base }
        return Self.dimmedTemplateImage(from: base, alpha: 0.45)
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

    private var accessibilityDescription: String {
        var parts = [L10n.t("app.name", "Common")]
        if isPaused {
            parts.append(L10n.t("menubar.status.paused", "Common"))
        }
        if notifications.authorization == .denied {
            parts.append(L10n.t("menubar.status.notifications_denied", "Common"))
        }
        if let text = modeText(now: env.now(), nextReminderDate: coordinator.nextReminderDate) {
            parts.append(text)
        }
        return parts.joined(separator: ", ")
    }

    private static func dimmedTemplateImage(from source: NSImage, alpha: CGFloat) -> NSImage {
        let size = source.size
        let image = NSImage(size: size, flipped: false) { rect in
            source.draw(in: rect, from: NSRect(origin: .zero, size: size), operation: .sourceOver, fraction: alpha)
            return true
        }
        image.isTemplate = true
        return image
    }
}
