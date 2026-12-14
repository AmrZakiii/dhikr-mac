import Foundation

// OWNER: lead (contract). Subagents must not change these types without approval.
// Pure value types. No UI, no SwiftData, no UserNotifications here.

public enum ReminderMode: String, Codable, CaseIterable, Sendable {
    case single      // one recitation per reminder (batch forced to 1), round-robin
    case grouped     // same phrase repeated, list order until that phrase is done
    case smartMix    // round-robin across phrases, batch = B
}

public enum SessionState: String, Codable, Sendable {
    case active, paused, completed, ended, timeExpired
    public var isFinished: Bool { self == .completed || self == .ended || self == .timeExpired }
}

public enum PauseReason: String, Codable, CaseIterable, Sendable {
    case manual            // user pressed Pause
    case sleep             // system sleep / screens asleep (auto-pause)
    case inactive          // user session resigned active (fast user switching / lock)
    case quietHours        // user-configured quiet hours
    case permissionDenied  // notification permission missing/revoked
    case launchRecovery    // restored after unexpected termination; user must Resume
}

public enum ReminderState: String, Codable, Sendable {
    case scheduled, pending, confirmed, snoozed, skipped, expired, canceled
    /// A reminder that is still the session's live logical reminder.
    public var isLive: Bool { self == .scheduled || self == .pending || self == .snoozed }
}

public enum EventSource: String, Codable, Sendable { case notification, manual }

public struct Phrase: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var textAr: String
    public var textEn: String?
    public var isCustom: Bool
    public var sortOrder: Int
    public var createdAt: Date
    public init(id: UUID = UUID(), textAr: String, textEn: String? = nil, isCustom: Bool, sortOrder: Int, createdAt: Date) {
        self.id = id; self.textAr = textAr; self.textEn = textEn; self.isCustom = isCustom; self.sortOrder = sortOrder; self.createdAt = createdAt
    }
}

/// One row of a plan / preset. target == 0 means excluded.
public struct PlanEntry: Codable, Hashable, Sendable {
    public var phraseId: UUID?
    public var phraseSnapshot: String
    public var target: Int
    public init(phraseId: UUID?, phraseSnapshot: String, target: Int) {
        self.phraseId = phraseId; self.phraseSnapshot = phraseSnapshot; self.target = target
    }
}

public struct Plan: Codable, Hashable, Sendable {
    public var entries: [PlanEntry]          // ordered; zero targets are excluded at start
    public var durationSeconds: TimeInterval // active time budget
    public var batchSize: Int                // B (ignored → 1 for .single)
    public var mode: ReminderMode
    public init(entries: [PlanEntry], durationSeconds: TimeInterval, batchSize: Int, mode: ReminderMode) {
        self.entries = entries; self.durationSeconds = durationSeconds; self.batchSize = batchSize; self.mode = mode
    }
    public var effectiveBatchSize: Int { mode == .single ? 1 : batchSize }
}

public struct Preset: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var plan: Plan
    public var sortOrder: Int
    public init(id: UUID = UUID(), name: String, plan: Plan, sortOrder: Int) {
        self.id = id; self.name = name; self.plan = plan; self.sortOrder = sortOrder
    }
}

public struct SessionTarget: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var phraseId: UUID?
    public var phraseSnapshot: String
    public var targetCount: Int
    public var sortOrder: Int
    public init(id: UUID = UUID(), phraseId: UUID?, phraseSnapshot: String, targetCount: Int, sortOrder: Int) {
        self.id = id; self.phraseId = phraseId; self.phraseSnapshot = phraseSnapshot; self.targetCount = targetCount; self.sortOrder = sortOrder
    }
}

public struct Session: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var presetId: UUID?
    public var startedAt: Date
    public var endedAt: Date?
    public var state: SessionState
    public var totalDurationSeconds: TimeInterval
    /// Active budget left as of `lastActiveAt` (when active) or as of the pause (when paused).
    public var remainingActiveSeconds: TimeInterval
    /// Wall-clock anchor while active; nil while paused/finished.
    public var lastActiveAt: Date?
    public var pauseReasons: Set<PauseReason>
    public var rotationCursor: Int
    public var planRevision: Int
    public var timezoneId: String
    public var mode: ReminderMode
    public var batchSize: Int
    /// User accepted a plan whose interval is < 2 min (floor drops to 15 s).
    public var allowFrequent: Bool
    /// Ordered. Targets removed mid-session with confirmed > 0 stay with targetCount == confirmed.
    public var targets: [SessionTarget]

    public init(id: UUID = UUID(), presetId: UUID?, startedAt: Date, endedAt: Date? = nil, state: SessionState,
                totalDurationSeconds: TimeInterval, remainingActiveSeconds: TimeInterval, lastActiveAt: Date?,
                pauseReasons: Set<PauseReason> = [], rotationCursor: Int = 0, planRevision: Int = 0,
                timezoneId: String, mode: ReminderMode, batchSize: Int, allowFrequent: Bool, targets: [SessionTarget]) {
        self.id = id; self.presetId = presetId; self.startedAt = startedAt; self.endedAt = endedAt; self.state = state
        self.totalDurationSeconds = totalDurationSeconds; self.remainingActiveSeconds = remainingActiveSeconds
        self.lastActiveAt = lastActiveAt; self.pauseReasons = pauseReasons; self.rotationCursor = rotationCursor
        self.planRevision = planRevision; self.timezoneId = timezoneId; self.mode = mode; self.batchSize = batchSize
        self.allowFrequent = allowFrequent; self.targets = targets
    }
    public var effectiveBatchSize: Int { mode == .single ? 1 : max(1, batchSize) }
}

public struct Reminder: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID                 // stable per logical batch
    public var sessionId: UUID
    public var targetId: UUID
    public var phraseSnapshot: String
    public var count: Int
    public var dueAt: Date
    public var expiresAt: Date?         // set when it becomes pending
    public var state: ReminderState
    public var generation: Int          // bumped on snooze / reissue
    public var notificationRequestId: String  // "\(id.uuidString)#\(generation)"
    public var snoozedUntil: Date?
    public var handledAt: Date?
    /// Planned interval used to compute the pending window.
    public var plannedInterval: TimeInterval
    public init(id: UUID = UUID(), sessionId: UUID, targetId: UUID, phraseSnapshot: String, count: Int, dueAt: Date,
                expiresAt: Date? = nil, state: ReminderState, generation: Int = 0, snoozedUntil: Date? = nil,
                handledAt: Date? = nil, plannedInterval: TimeInterval) {
        self.id = id; self.sessionId = sessionId; self.targetId = targetId; self.phraseSnapshot = phraseSnapshot
        self.count = count; self.dueAt = dueAt; self.expiresAt = expiresAt; self.state = state; self.generation = generation
        self.notificationRequestId = Reminder.requestId(id, generation); self.snoozedUntil = snoozedUntil
        self.handledAt = handledAt; self.plannedInterval = plannedInterval
    }
    public static func requestId(_ id: UUID, _ generation: Int) -> String { "\(id.uuidString)#\(generation)" }
    /// Parses a notification request id back to (reminderId, generation).
    public static func parse(requestId: String) -> (UUID, Int)? {
        let parts = requestId.split(separator: "#")
        guard parts.count == 2, let id = UUID(uuidString: String(parts[0])), let g = Int(parts[1]) else { return nil }
        return (id, g)
    }
}

public struct CompletionEvent: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var sessionId: UUID?
    public var targetId: UUID?
    public var phraseId: UUID?
    public var phraseSnapshot: String
    public var count: Int
    public var source: EventSource
    public var reminderId: UUID?
    public var generation: Int?
    public var createdAt: Date
    public var timezoneId: String
    public var reversalOf: UUID?
    public init(id: UUID = UUID(), sessionId: UUID?, targetId: UUID?, phraseId: UUID?, phraseSnapshot: String, count: Int,
                source: EventSource, reminderId: UUID? = nil, generation: Int? = nil, createdAt: Date,
                timezoneId: String, reversalOf: UUID? = nil) {
        self.id = id; self.sessionId = sessionId; self.targetId = targetId; self.phraseId = phraseId
        self.phraseSnapshot = phraseSnapshot; self.count = count; self.source = source; self.reminderId = reminderId
        self.generation = generation; self.createdAt = createdAt; self.timezoneId = timezoneId; self.reversalOf = reversalOf
    }
}

public struct Routine: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var presetId: UUID
    /// Minutes after local midnight.
    public var localStartMinutes: Int
    public var enabled: Bool
    /// "yyyy-MM-dd" in the local calendar of the day it last ran (created a session or was offered).
    public var lastRunLocalDateKey: String?
    public init(id: UUID = UUID(), presetId: UUID, localStartMinutes: Int, enabled: Bool, lastRunLocalDateKey: String? = nil) {
        self.id = id; self.presetId = presetId; self.localStartMinutes = localStartMinutes; self.enabled = enabled
        self.lastRunLocalDateKey = lastRunLocalDateKey
    }
}

/// Everything about the one current (or most recent) session, persisted atomically.
public struct EngineState: Codable, Hashable, Sendable {
    public var session: Session
    /// The single live logical reminder, or the last handled one (state not live). nil = none yet.
    public var reminder: Reminder?
    /// Credited events of this session (source of truth for confirmed counts).
    public var events: [CompletionEvent]
    public init(session: Session, reminder: Reminder?, events: [CompletionEvent]) {
        self.session = session; self.reminder = reminder; self.events = events
    }
}

/// Side effects the engine asks the app to perform AFTER the new state is persisted.
public enum EngineEffect: Hashable, Sendable {
    case scheduleNotification(Reminder)              // fire at reminder.dueAt
    case cancelNotification(requestId: String)       // remove pending AND delivered
}
