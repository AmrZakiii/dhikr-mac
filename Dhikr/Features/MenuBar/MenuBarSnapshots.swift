#if SNAPSHOT
import SwiftUI

private final class SnapshotMutableClock: Clock {
    var current: Date
    init(_ date: Date) { self.current = date }
    func now() -> Date { current }
}

@MainActor
private func makePendingPopoverEnv(lang: AppLanguage) -> AppEnvironment {
    let repo = InMemoryRepository()
    let defaults = UserDefaults(suiteName: "dhikr.snapshot.pending.\(UUID().uuidString)")!
    let settings = SettingsStore(defaults: defaults)
    settings.language = lang
    L10n.language = lang

    let clock = SnapshotMutableClock(snapshotNow.addingTimeInterval(-600))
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
    // Advance clock past the 8-minute initial interval so reminder becomes .pending.
    clock.current = snapshotNow
    coordinator.handleWake()
    return env
}

// Owned by N1. Registers Popover, ManualCounter, PlanEditor, and Onboarding snapshot fixtures.
@MainActor func registerMenuBarSnapshots() {
    // 1. Popover — Idle
    SnapshotRegistry.add("popover-idle", size: CGSize(width: 360, height: 640), setup: { env in
        env.notifications.authorization = .authorized
    }) { _ in
        AnyView(PopoverRootView())
    }

    // 2. Popover — Active session with partial progress
    SnapshotRegistry.add("popover-active", size: CGSize(width: 360, height: 620), setup: { env in
        env.notifications.authorization = .authorized
        try? env.coordinator.start(plan: env.defaultPlan(), allowFrequent: false)
        if let targets = env.coordinator.state?.session.targets {
            if targets.indices.contains(0) {
                env.coordinator.logManual(targetId: targets[0].id, count: 100)
            }
            if targets.indices.contains(1) {
                env.coordinator.logManual(targetId: targets[1].id, count: 100)
            }
        }
    }) { _ in
        AnyView(PopoverRootView())
    }

    // 3. Popover — Pending reminder card
    SnapshotRegistry.add("popover-pending", size: CGSize(width: 360, height: 640)) { env in
        let pendingEnv = makePendingPopoverEnv(lang: env.settings.language)
        return AnyView(PopoverRootView().environmentObject(pendingEnv))
    }

    // 4. Popover — Paused (manual)
    SnapshotRegistry.add("popover-paused", size: CGSize(width: 360, height: 620), setup: { env in
        env.notifications.authorization = .authorized
        try? env.coordinator.start(plan: env.defaultPlan(), allowFrequent: false)
        if let first = env.coordinator.state?.session.targets.first {
            env.coordinator.logManual(targetId: first.id, count: 50)
        }
        env.coordinator.pauseByUser()
    }) { _ in
        AnyView(PopoverRootView())
    }

    // 4b. Popover — Paused (launch recovery + notification permission banner)
    SnapshotRegistry.add("popover-recovery", size: CGSize(width: 360, height: 620), setup: { env in
        env.notifications.authorization = .notDetermined
        try? env.coordinator.start(plan: env.defaultPlan(), allowFrequent: false)
        if let first = env.coordinator.state?.session.targets.first {
            env.coordinator.logManual(targetId: first.id, count: 50)
        }
        env.coordinator.prepareForQuit()
    }) { _ in
        AnyView(PopoverRootView())
    }

    // 5. Popover — Completed
    SnapshotRegistry.add("popover-completed", size: CGSize(width: 360, height: 520), setup: { env in
        env.notifications.authorization = .authorized
        let firstTwo = Array(env.phrases.prefix(2)).map {
            PlanEntry(phraseId: $0.id, phraseSnapshot: $0.textAr, target: 20)
        }
        let plan = Plan(entries: firstTwo, durationSeconds: 2 * 3600, batchSize: 10, mode: .smartMix)
        try? env.coordinator.start(plan: plan, allowFrequent: false)
        for target in env.coordinator.state?.session.targets ?? [] {
            env.coordinator.logManual(targetId: target.id, count: target.targetCount)
        }
    }) { _ in
        AnyView(PopoverRootView())
    }

    // 6. Plan Editor — New Session
    SnapshotRegistry.add("plan-editor-new", size: CGSize(width: 720, height: 900), setup: { env in
        env.notifications.authorization = .authorized
    }) { _ in
        AnyView(PlanEditorView(context: .newSession))
    }

    // 7. Plan Editor — Edit Active Session
    SnapshotRegistry.add("plan-editor-active", size: CGSize(width: 720, height: 980), setup: { env in
        env.notifications.authorization = .authorized
        try? env.coordinator.start(plan: env.defaultPlan(), allowFrequent: false)
        if let targets = env.coordinator.state?.session.targets, targets.count >= 2 {
            env.coordinator.logManual(targetId: targets[0].id, count: 60)
            env.coordinator.logManual(targetId: targets[1].id, count: 30)
        }
    }) { _ in
        AnyView(PlanEditorView(context: .editActiveSession))
    }

    // 8. Manual Counter — Active session mode
    SnapshotRegistry.add("manual-counter", size: CGSize(width: 360, height: 260), setup: { env in
        env.notifications.authorization = .authorized
        try? env.coordinator.start(plan: env.defaultPlan(), allowFrequent: false)
    }) { _ in
        AnyView(
            ManualCounterView(onClose: {})
                .padding(DS.Spacing.lg)
                .background(DS.background)
        )
    }

    // 8b. Popover — Help section expanded
    SnapshotRegistry.add("popover-help", size: CGSize(width: 360, height: 640), setup: { env in
        env.notifications.authorization = .authorized
    }) { _ in
        AnyView(PopoverRootView(initialShowHelp: true))
    }

    // 9. Onboarding — Step 1 Welcome
    SnapshotRegistry.add("onboarding-welcome", size: CGSize(width: 560, height: 540)) { _ in
        AnyView(OnboardingView(initialStep: 0))
    }

    // 10. Onboarding — Step 3 Plan
    SnapshotRegistry.add("onboarding-plan", size: CGSize(width: 560, height: 680)) { _ in
        AnyView(OnboardingView(initialStep: 2))
    }

    // 11. Onboarding — Step 4 Notifications (denied state)
    SnapshotRegistry.add("onboarding-notifications", size: CGSize(width: 560, height: 520), setup: { env in
        env.notifications.authorization = .denied
    }) { _ in
        AnyView(OnboardingView(initialStep: 3))
    }
}
#endif
