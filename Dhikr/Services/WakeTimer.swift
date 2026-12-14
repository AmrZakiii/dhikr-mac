import AppKit
import Foundation

// OWNER: H3. Wall-clock single DispatchSourceTimer wake scheduler + significant time/wake observers.
@MainActor
final class WakeTimer: WakeScheduling {
    private var timer: DispatchSourceTimer?
    private var lastCoordinatorDate: Date?
    private var workspaceTokens: [NSObjectProtocol] = []
    private var defaultCenterTokens: [NSObjectProtocol] = []

    private let nowProvider: @Sendable () -> Date
    private let timeScale: Double

    var onFire: (() -> Void)?
    var routineProvider: (() -> Routine?)?

    init(
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        timeScale: Double = 1.0
    ) {
        self.nowProvider = nowProvider
        self.timeScale = max(1.0, timeScale)
    }

    deinit {
        timer?.cancel()
        let wsCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens {
            wsCenter.removeObserver(token)
        }
        let defCenter = NotificationCenter.default
        for token in defaultCenterTokens {
            defCenter.removeObserver(token)
        }
    }

    nonisolated func scheduleWake(at date: Date?) {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                self.applyWakeSchedule(at: date)
            }
        } else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.applyWakeSchedule(at: date)
                }
            }
        }
    }

    /// Recomputes the wake timer (e.g. when a routine setting changes while no session is active).
    func refreshRoutineSchedule() {
        applyWakeSchedule(at: lastCoordinatorDate)
    }

    func startObservingSystemEvents() {
        guard workspaceTokens.isEmpty && defaultCenterTokens.isEmpty else { return }

        let wsCenter = NSWorkspace.shared.notificationCenter
        let wakeToken = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onFire?()
            }
        }
        workspaceTokens.append(wakeToken)

        let defCenter = NotificationCenter.default
        let timeNames: [NSNotification.Name] = [
            .NSSystemClockDidChange,
            .NSSystemTimeZoneDidChange,
            .NSCalendarDayChanged
        ]
        for name in timeNames {
            let token = defCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onFire?()
                }
            }
            defaultCenterTokens.append(token)
        }
    }

    func stop() {
        timer?.cancel()
        timer = nil
        let wsCenter = NSWorkspace.shared.notificationCenter
        for token in workspaceTokens {
            wsCenter.removeObserver(token)
        }
        workspaceTokens.removeAll()
        let defCenter = NotificationCenter.default
        for token in defaultCenterTokens {
            defCenter.removeObserver(token)
        }
        defaultCenterTokens.removeAll()
    }

    // MARK: - Private

    private func applyWakeSchedule(at coordinatorDate: Date?) {
        lastCoordinatorDate = coordinatorDate
        timer?.cancel()
        timer = nil

        let now = nowProvider()
        let effectiveCoordinatorDate = coordinatorDate.map { $0 <= now ? now.addingTimeInterval(5) : $0 }
        let routineDate = nextRoutineFireDate(after: now)
        let targetDate: Date?
        switch (effectiveCoordinatorDate, routineDate) {
        case (let a?, let b?):
            targetDate = min(a, b)
        case (let a?, nil):
            targetDate = a
        case (nil, let b?):
            targetDate = b
        case (nil, nil):
            targetDate = nil
        }

        guard let targetDate else { return }

        let clockInterval = targetDate.timeIntervalSince(now)
        let minRealDelay: TimeInterval = timeScale > 1.0 ? 0.2 : 1.0
        let realDelay = max(minRealDelay, clockInterval / timeScale)
        let leewayMs = max(200, min(1000, Int((1000.0 / timeScale).rounded())))

        let source = DispatchSource.makeTimerSource(flags: [], queue: .main)
        source.schedule(
            wallDeadline: .now() + realDelay,
            repeating: .never,
            leeway: .milliseconds(leewayMs)
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.timer?.cancel()
                self?.timer = nil
                self?.onFire?()
            }
        }
        self.timer = source
        source.resume()
    }

    private func nextRoutineFireDate(after now: Date) -> Date? {
        guard let routine = routineProvider?(), routine.enabled else { return nil }
        let calendar = Calendar.current
        let todayKey = RoutineEvaluator.dateKey(for: now, calendar: calendar)
        if let lastKey = routine.lastRunLocalDateKey, lastKey >= todayKey {
            return nil
        }
        let clamped = max(0, min(1439, routine.localStartMinutes))
        let startOfDay = calendar.startOfDay(for: now)
        let comps = DateComponents(hour: clamped / 60, minute: clamped % 60, second: 0)
        guard let todayStart = calendar.nextDate(
            after: startOfDay.addingTimeInterval(-1),
            matching: comps,
            matchingPolicy: .nextTime,
            repeatedTimePolicy: .first,
            direction: .forward
        ) else {
            return nil
        }
        return todayStart > now ? todayStart : nil
    }
}
