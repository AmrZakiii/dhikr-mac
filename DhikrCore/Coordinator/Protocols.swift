import Foundation

/// Abstraction over wall-clock time for deterministic testing.
public protocol Clock {
    func now() -> Date
}

/// Production clock backed by `Date()`.
public struct SystemClock: Clock, Sendable {
    public init() {}
    public func now() -> Date { Date() }
}

/// Synchronous notification scheduling boundary (implemented by UNUserNotificationCenter adapter).
public protocol NotificationScheduling: AnyObject {
    /// Schedules `reminder` to fire at `reminder.dueAt` (or immediately if in the past).
    func schedule(_ reminder: Reminder, silent: Bool)
    /// Removes both pending and delivered notifications matching `requestIds`.
    func cancel(requestIds: [String])
}

/// Synchronous wake/timer scheduling boundary.
public protocol WakeScheduling: AnyObject {
    /// Schedules a wake callback at `date`, or cancels any pending wake when `nil`.
    func scheduleWake(at date: Date?)
}

/// Persistence boundary for sessions, completion events, phrases, presets, and daily routine.
public protocol DhikrRepository: AnyObject {
    func loadCurrentState() throws -> EngineState?
    func save(_ state: EngineState) throws
    func appendStandaloneEvent(_ event: CompletionEvent) throws
    func allEvents() throws -> [CompletionEvent]
    func sessionHistory(limit: Int) throws -> [EngineState]
    func loadPhrases() throws -> [Phrase]
    func savePhrases(_ p: [Phrase]) throws
    func loadPresets() throws -> [Preset]
    func savePreset(_ p: Preset) throws
    func deletePreset(id: UUID) throws
    func loadRoutine() throws -> Routine?
    func saveRoutine(_ r: Routine?) throws
    func deleteAllData() throws
}

/// Stores last active heartbeat timestamp and clean-shutdown marker across launches.
public protocol HeartbeatStore: AnyObject {
    var lastHeartbeat: Date? { get set }
    var cleanShutdown: Bool { get set }
}

/// `UserDefaults`-backed implementation of `HeartbeatStore`.
public final class UserDefaultsHeartbeatStore: HeartbeatStore {
    private let defaults: UserDefaults
    private let heartbeatKey: String
    private let cleanShutdownKey: String

    public init(defaults: UserDefaults = .standard, keyPrefix: String = "dhikr.") {
        self.defaults = defaults
        self.heartbeatKey = "\(keyPrefix)lastHeartbeat"
        self.cleanShutdownKey = "\(keyPrefix)cleanShutdown"
    }

    public var lastHeartbeat: Date? {
        get { defaults.object(forKey: heartbeatKey) as? Date }
        set {
            if let newValue {
                defaults.set(newValue, forKey: heartbeatKey)
            } else {
                defaults.removeObject(forKey: heartbeatKey)
            }
        }
    }

    public var cleanShutdown: Bool {
        get { defaults.bool(forKey: cleanShutdownKey) }
        set { defaults.set(newValue, forKey: cleanShutdownKey) }
    }
}

/// Runtime settings read dynamically by `SessionCoordinator`.
public struct CoordinatorSettings: Equatable, Hashable, Sendable {
    public var silent: Bool
    public var snoozeMinutes: Int
    public var autoPause: Bool
    public var quietHours: QuietHours?

    public init(
        silent: Bool = false,
        snoozeMinutes: Int = 5,
        autoPause: Bool = true,
        quietHours: QuietHours? = nil
    ) {
        self.silent = silent
        self.snoozeMinutes = snoozeMinutes
        self.autoPause = autoPause
        self.quietHours = quietHours
    }
}

/// Errors surfaced by `SessionCoordinator`.
public enum CoordinatorError: Error, Equatable, Hashable, Sendable {
    case persistenceFailed(String)
    case sessionAlreadyActive
    case noSession
    case invalidPlan(PlanError)
    case staleAction
}
