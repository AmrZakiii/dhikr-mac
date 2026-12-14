#if SNAPSHOT
import SwiftUI

@MainActor
func registerMainWindowSnapshots() {
    let windowSize = CGSize(width: 720, height: 640)

    SnapshotRegistry.add("main-history", size: windowSize, setup: { env in
        env.mainTab = .history
        seedHistoryFixture(in: env)
    }) { _ in
        AnyView(MainWindowView(referenceDate: snapshotNow))
    }

    SnapshotRegistry.add("main-presets", size: windowSize, setup: { env in
        env.mainTab = .presets
    }) { _ in
        AnyView(MainWindowView(referenceDate: snapshotNow))
    }

    SnapshotRegistry.add("main-settings", size: windowSize, setup: { env in
        env.mainTab = .settings
        env.settings.quietHoursEnabled = true
        env.loginItem.status = .requiresApproval
    }) { _ in
        AnyView(MainWindowView(referenceDate: snapshotNow))
    }

    SnapshotRegistry.add("main-plan", size: windowSize, setup: { env in
        env.mainTab = .plan
    }) { _ in
        AnyView(MainWindowView(referenceDate: snapshotNow))
    }
}

@MainActor
private func seedHistoryFixture(in env: AppEnvironment) {
    let calendar = Calendar.current
    let tzId = calendar.timeZone.identifier
    let phrases = env.phrases
    guard let firstPhrase = phrases.first else { return }

    // Seed an older historical event so LIFETIME (24,850) is distinct from WEEK (3,240), matching PDF p.6.
    if let olderDate = calendar.date(byAdding: .day, value: -20, to: snapshotNow) {
        let olderEvent = CompletionEvent(
            sessionId: nil,
            targetId: nil,
            phraseId: firstPhrase.id,
            phraseSnapshot: firstPhrase.textAr,
            count: 21_610,
            source: .manual,
            createdAt: olderDate,
            timezoneId: tzId
        )
        try? env.repository.appendStandaloneEvent(olderEvent)
    }

    // Seed previous 6 days so the 7-day bar chart mirrors the design reference (500, 600, 450, 600, 300, 370).
    let pastDayTotals: [(daysAgo: Int, count: Int)] = [
        (6, 500),
        (5, 600),
        (4, 450),
        (3, 600),
        (2, 300),
        (1, 370)
    ]

    for entry in pastDayTotals {
        let dayDate = calendar.date(byAdding: .day, value: -entry.daysAgo, to: snapshotNow) ?? snapshotNow
        if entry.daysAgo == 1 {
            // Save a completed past session for yesterday so Previous Sessions shows realistic history.
            let target = SessionTarget(
                phraseId: firstPhrase.id,
                phraseSnapshot: firstPhrase.textAr,
                targetCount: 370,
                sortOrder: 0
            )
            let session = Session(
                presetId: env.presets.first?.id,
                startedAt: dayDate,
                endedAt: dayDate.addingTimeInterval(3 * 3600),
                state: .completed,
                totalDurationSeconds: 3 * 3600,
                remainingActiveSeconds: 0,
                lastActiveAt: nil,
                timezoneId: tzId,
                mode: .smartMix,
                batchSize: 10,
                allowFrequent: false,
                targets: [target]
            )
            let event = CompletionEvent(
                sessionId: session.id,
                targetId: target.id,
                phraseId: firstPhrase.id,
                phraseSnapshot: firstPhrase.textAr,
                count: entry.count,
                source: .notification,
                createdAt: dayDate.addingTimeInterval(3600),
                timezoneId: tzId
            )
            try? env.repository.save(EngineState(session: session, reminder: nil, events: [event]))
        } else {
            let event = CompletionEvent(
                sessionId: nil,
                targetId: nil,
                phraseId: firstPhrase.id,
                phraseSnapshot: firstPhrase.textAr,
                count: entry.count,
                source: .manual,
                createdAt: dayDate,
                timezoneId: tzId
            )
            try? env.repository.appendStandaloneEvent(event)
        }
    }

    // Start today's session using the Work preset (600 across 7 phrases) and log manual progress.
    let plan = env.defaultPlan()
    try? env.coordinator.start(plan: plan, presetId: env.presets.dropFirst().first?.id, allowFrequent: false)
    if let targets = env.coordinator.state?.session.targets {
        let progress = [100, 80, 70, 60, 60, 30, 20]
        for (target, count) in zip(targets, progress) {
            _ = env.coordinator.logManual(targetId: target.id, count: count)
        }
    }
}
#endif
