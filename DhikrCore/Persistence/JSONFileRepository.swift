import Foundation

/// On-disk Codable snapshot stored by `JSONFileRepository`.
public struct StoreFile: Codable, Equatable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var phrases: [Phrase]
    public var presets: [Preset]
    public var routine: Routine?
    public var sessions: [EngineState]
    public var standaloneEvents: [CompletionEvent]

    public init(
        schemaVersion: Int = StoreFile.currentSchemaVersion,
        phrases: [Phrase],
        presets: [Preset],
        routine: Routine?,
        sessions: [EngineState],
        standaloneEvents: [CompletionEvent]
    ) {
        self.schemaVersion = schemaVersion
        self.phrases = phrases
        self.presets = presets
        self.routine = routine
        self.sessions = sessions
        self.standaloneEvents = standaloneEvents
    }
}

/// Errors specific to repository loading and schema versioning.
public enum RepositoryError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(Int)
    case readFailed(String)
    case simulatedFailure
}

/// Shared seed builder and store mutation logic for JSON and in-memory repositories.
private enum RepositorySupport {
    private static let seedDate = Date(timeIntervalSince1970: 0)

    private static let seedPhraseIDs: [UUID] = [
        UUID(uuidString: "00000000-0000-4000-8000-000000000001")!,
        UUID(uuidString: "00000000-0000-4000-8000-000000000002")!,
        UUID(uuidString: "00000000-0000-4000-8000-000000000003")!,
        UUID(uuidString: "00000000-0000-4000-8000-000000000004")!,
        UUID(uuidString: "00000000-0000-4000-8000-000000000005")!,
        UUID(uuidString: "00000000-0000-4000-8000-000000000006")!,
        UUID(uuidString: "00000000-0000-4000-8000-000000000007")!,
    ]

    private static let seedPresetIDs: [UUID] = [
        UUID(uuidString: "00000000-0000-4000-8001-000000000001")!,
        UUID(uuidString: "00000000-0000-4000-8001-000000000002")!,
        UUID(uuidString: "00000000-0000-4000-8001-000000000003")!,
    ]

    static func makeSeededStore() -> StoreFile {
        let phrases: [Phrase] = SeedPhrases.all.enumerated().map { index, seed in
            Phrase(
                id: seedPhraseIDs[index],
                textAr: seed.ar,
                textEn: seed.en,
                isCustom: false,
                sortOrder: index,
                createdAt: seedDate
            )
        }

        let firstFour = Array(phrases.prefix(4))
        let morning = Preset(
            id: seedPresetIDs[0],
            name: "morning",
            plan: Plan(
                entries: firstFour.map { PlanEntry(phraseId: $0.id, phraseSnapshot: $0.textAr, target: 25) },
                durationSeconds: 2 * 3600,
                batchSize: 5,
                mode: .smartMix
            ),
            sortOrder: 0
        )

        let work = Preset(
            id: seedPresetIDs[1],
            name: "work",
            plan: Plan(
                entries: zip(phrases, SeedPhrases.all).map { phrase, seed in
                    PlanEntry(phraseId: phrase.id, phraseSnapshot: phrase.textAr, target: seed.defaultTarget)
                },
                durationSeconds: 8 * 3600,
                batchSize: 10,
                mode: .smartMix
            ),
            sortOrder: 1
        )

        let evening = Preset(
            id: seedPresetIDs[2],
            name: "evening",
            plan: Plan(
                entries: firstFour.map { PlanEntry(phraseId: $0.id, phraseSnapshot: $0.textAr, target: 50) },
                durationSeconds: 3 * 3600,
                batchSize: 10,
                mode: .smartMix
            ),
            sortOrder: 2
        )

        return StoreFile(
            schemaVersion: StoreFile.currentSchemaVersion,
            phrases: phrases,
            presets: [morning, work, evening],
            routine: nil,
            sessions: [],
            standaloneEvents: []
        )
    }

    static func currentState(in store: StoreFile) -> EngineState? {
        store.sessions.enumerated().max { lhs, rhs in
            if lhs.element.session.startedAt == rhs.element.session.startedAt {
                return lhs.offset < rhs.offset
            }
            return lhs.element.session.startedAt < rhs.element.session.startedAt
        }?.element
    }

    static func upsertSession(_ state: EngineState, in store: inout StoreFile) {
        if let idx = store.sessions.firstIndex(where: { $0.session.id == state.session.id }) {
            store.sessions[idx] = state
        } else {
            store.sessions.append(state)
        }
    }

    static func allEvents(in store: StoreFile) -> [CompletionEvent] {
        (store.sessions.flatMap(\.events) + store.standaloneEvents)
            .sorted { $0.createdAt < $1.createdAt }
    }

    static func sessionHistory(limit: Int, in store: StoreFile) -> [EngineState] {
        guard limit > 0 else { return [] }
        return Array(
            store.sessions
                .sorted { $0.session.startedAt > $1.session.startedAt }
                .prefix(limit)
        )
    }

    static func upsertPreset(_ preset: Preset, in store: inout StoreFile) {
        if let idx = store.presets.firstIndex(where: { $0.id == preset.id }) {
            store.presets[idx] = preset
        } else {
            store.presets.append(preset)
        }
    }

    static func deletePreset(id: UUID, in store: inout StoreFile) {
        store.presets.removeAll { $0.id == id }
        if var routine = store.routine, routine.presetId == id {
            routine.enabled = false
            store.routine = routine
        }
    }
}

/// Atomic JSON-file persistence implementing `DhikrRepository`.
/// Loads lazily, caches in memory, preserves corrupt files aside, and refuses unknown future schemas.
public final class JSONFileRepository: DhikrRepository {
    public let fileURL: URL
    public private(set) var recoveredFromCorruption: Bool = false

    private var cache: StoreFile?
    private let fileManager: FileManager
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL = JSONFileRepository.defaultURL(), fileManager: FileManager = .default) {
        self.fileURL = fileURL
        self.fileManager = fileManager

        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        enc.dateEncodingStrategy = .secondsSince1970
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let seconds = try? container.decode(Double.self) {
                return Date(timeIntervalSince1970: seconds)
            }
            if let isoString = try? container.decode(String.self) {
                let fractional = ISO8601DateFormatter()
                fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                if let date = fractional.date(from: isoString) {
                    return date
                }
                let standard = ISO8601DateFormatter()
                standard.formatOptions = [.withInternetDateTime]
                if let date = standard.date(from: isoString) {
                    return date
                }
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid ISO-8601 date string: \(isoString)"
                )
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected numeric timestamp or ISO-8601 date string"
            )
        }
        self.decoder = dec
    }

    public static func defaultURL() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Dhikr", isDirectory: true)
            .appendingPathComponent("store.json")
    }

    public func loadCurrentState() throws -> EngineState? {
        let store = try ensureLoaded()
        return RepositorySupport.currentState(in: store)
    }

    public func save(_ state: EngineState) throws {
        var store = try ensureLoaded()
        RepositorySupport.upsertSession(state, in: &store)
        try write(store)
    }

    public func appendStandaloneEvent(_ event: CompletionEvent) throws {
        var store = try ensureLoaded()
        store.standaloneEvents.append(event)
        try write(store)
    }

    public func allEvents() throws -> [CompletionEvent] {
        let store = try ensureLoaded()
        return RepositorySupport.allEvents(in: store)
    }

    public func sessionHistory(limit: Int) throws -> [EngineState] {
        let store = try ensureLoaded()
        return RepositorySupport.sessionHistory(limit: limit, in: store)
    }

    public func loadPhrases() throws -> [Phrase] {
        let store = try ensureLoaded()
        return store.phrases.sorted { $0.sortOrder < $1.sortOrder }
    }

    public func savePhrases(_ p: [Phrase]) throws {
        var store = try ensureLoaded()
        store.phrases = p
        try write(store)
    }

    public func loadPresets() throws -> [Preset] {
        let store = try ensureLoaded()
        return store.presets.sorted { $0.sortOrder < $1.sortOrder }
    }

    public func savePreset(_ p: Preset) throws {
        var store = try ensureLoaded()
        RepositorySupport.upsertPreset(p, in: &store)
        try write(store)
    }

    public func deletePreset(id: UUID) throws {
        var store = try ensureLoaded()
        RepositorySupport.deletePreset(id: id, in: &store)
        try write(store)
    }

    public func loadRoutine() throws -> Routine? {
        let store = try ensureLoaded()
        return store.routine
    }

    public func saveRoutine(_ r: Routine?) throws {
        var store = try ensureLoaded()
        store.routine = r
        try write(store)
    }

    public func deleteAllData() throws {
        var store = try ensureLoaded()
        store.sessions = []
        store.standaloneEvents = []
        try write(store)
    }

    // MARK: - Private

    private struct SchemaProbe: Decodable {
        let schemaVersion: Int
    }

    private func ensureLoaded() throws -> StoreFile {
        if let cache {
            return cache
        }

        guard fileManager.fileExists(atPath: fileURL.path) else {
            let seeded = RepositorySupport.makeSeededStore()
            self.cache = seeded
            return seeded
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw RepositoryError.readFailed(error.localizedDescription)
        }

        if let probe = try? decoder.decode(SchemaProbe.self, from: data) {
            if probe.schemaVersion > StoreFile.currentSchemaVersion || probe.schemaVersion < 1 {
                throw RepositoryError.unsupportedSchemaVersion(probe.schemaVersion)
            }
        }

        do {
            let decoded = try decoder.decode(StoreFile.self, from: data)
            if decoded.schemaVersion > StoreFile.currentSchemaVersion || decoded.schemaVersion < 1 {
                throw RepositoryError.unsupportedSchemaVersion(decoded.schemaVersion)
            }
            self.cache = decoded
            return decoded
        } catch let repoErr as RepositoryError {
            throw repoErr
        } catch {
            try quarantineCorruptFile()
            let fresh = RepositorySupport.makeSeededStore()
            self.cache = fresh
            return fresh
        }
    }

    private func quarantineCorruptFile() throws {
        let dir = fileURL.deletingLastPathComponent()
        let stem = fileURL.deletingPathExtension().lastPathComponent
        let baseName = stem.isEmpty ? "store" : stem
        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        var candidate = dir.appendingPathComponent("\(baseName).corrupt-\(timestamp).json")
        var suffix = 1
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(baseName).corrupt-\(timestamp)-\(suffix).json")
            suffix += 1
        }
        try fileManager.moveItem(at: fileURL, to: candidate)
        recoveredFromCorruption = true
    }

    private func write(_ store: StoreFile) throws {
        let dir = fileURL.deletingLastPathComponent()
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encoder.encode(store)
        try data.write(to: fileURL, options: .atomic)
        self.cache = store
    }
}

/// In-memory `DhikrRepository` for unit tests, matching `JSONFileRepository` semantics.
public final class InMemoryRepository: DhikrRepository {
    public var failNextSave: Bool = false
    private var store: StoreFile

    public init() {
        self.store = RepositorySupport.makeSeededStore()
    }

    public func loadCurrentState() throws -> EngineState? {
        RepositorySupport.currentState(in: store)
    }

    public func save(_ state: EngineState) throws {
        try guardWrite()
        RepositorySupport.upsertSession(state, in: &store)
    }

    public func appendStandaloneEvent(_ event: CompletionEvent) throws {
        try guardWrite()
        store.standaloneEvents.append(event)
    }

    public func allEvents() throws -> [CompletionEvent] {
        RepositorySupport.allEvents(in: store)
    }

    public func sessionHistory(limit: Int) throws -> [EngineState] {
        RepositorySupport.sessionHistory(limit: limit, in: store)
    }

    public func loadPhrases() throws -> [Phrase] {
        store.phrases.sorted { $0.sortOrder < $1.sortOrder }
    }

    public func savePhrases(_ p: [Phrase]) throws {
        try guardWrite()
        store.phrases = p
    }

    public func loadPresets() throws -> [Preset] {
        store.presets.sorted { $0.sortOrder < $1.sortOrder }
    }

    public func savePreset(_ p: Preset) throws {
        try guardWrite()
        RepositorySupport.upsertPreset(p, in: &store)
    }

    public func deletePreset(id: UUID) throws {
        try guardWrite()
        RepositorySupport.deletePreset(id: id, in: &store)
    }

    public func loadRoutine() throws -> Routine? {
        store.routine
    }

    public func saveRoutine(_ r: Routine?) throws {
        try guardWrite()
        store.routine = r
    }

    public func deleteAllData() throws {
        try guardWrite()
        store.sessions = []
        store.standaloneEvents = []
    }

    private func guardWrite() throws {
        if failNextSave {
            failNextSave = false
            throw RepositoryError.simulatedFailure
        }
    }
}
