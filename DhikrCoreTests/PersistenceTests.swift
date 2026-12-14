import XCTest
@testable import DhikrCore

final class PersistenceTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DhikrPersistenceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testSeedingHappensOnceWithExactPhrasesAndPresets() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("store.json")

        let repo1 = JSONFileRepository(fileURL: fileURL)
        let phrases = try repo1.loadPhrases()
        XCTAssertEqual(phrases.count, 7)
        for (idx, seed) in SeedPhrases.all.enumerated() {
            XCTAssertEqual(phrases[idx].textAr, seed.ar)
            XCTAssertEqual(phrases[idx].textEn, seed.en)
            XCTAssertFalse(phrases[idx].isCustom)
            XCTAssertEqual(phrases[idx].sortOrder, idx)
        }

        let presets = try repo1.loadPresets()
        XCTAssertEqual(presets.map(\.name), ["morning", "work", "evening"])

        let morning = presets[0]
        XCTAssertEqual(morning.plan.entries.count, 4)
        XCTAssertEqual(morning.plan.entries.map(\.target), [25, 25, 25, 25])
        XCTAssertEqual(morning.plan.durationSeconds, 2 * 3600)
        XCTAssertEqual(morning.plan.batchSize, 5)
        XCTAssertEqual(morning.plan.mode, .smartMix)

        let work = presets[1]
        XCTAssertEqual(work.plan.entries.count, 7)
        XCTAssertEqual(work.plan.entries.map(\.target), [100, 100, 100, 100, 100, 50, 50])
        XCTAssertEqual(work.plan.durationSeconds, 8 * 3600)
        XCTAssertEqual(work.plan.batchSize, 10)
        XCTAssertEqual(work.plan.mode, .smartMix)

        let evening = presets[2]
        XCTAssertEqual(evening.plan.entries.count, 4)
        XCTAssertEqual(evening.plan.entries.map(\.target), [50, 50, 50, 50])
        XCTAssertEqual(evening.plan.durationSeconds, 3 * 3600)
        XCTAssertEqual(evening.plan.batchSize, 10)
        XCTAssertEqual(evening.plan.mode, .smartMix)

        // Mutate and reload on a new repository instance: must not re-seed
        let custom = Phrase(textAr: SeedPhrases.testimony, textEn: nil, isCustom: true, sortOrder: 7, createdAt: t0)
        try repo1.savePhrases(phrases + [custom])
        try repo1.deletePreset(id: morning.id)

        let repo2 = JSONFileRepository(fileURL: fileURL)
        XCTAssertEqual(try repo2.loadPhrases().count, 8)
        XCTAssertEqual(try repo2.loadPresets().map(\.name), ["work", "evening"])
    }

    func testDataPersistsAcrossNewRepositoryInstance() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("nested/store.json")

        let engine = SessionEngine()
        let repo1 = JSONFileRepository(fileURL: fileURL)
        let phrases = try repo1.loadPhrases()
        let plan1 = Plan(entries: [PlanEntry(phraseId: phrases[0].id, phraseSnapshot: phrases[0].textAr, target: 10)], durationSeconds: 600, batchSize: 5, mode: .grouped)
        var (state1, _) = try engine.start(plan: plan1, now: t0, timeZone: TimeZone(identifier: "UTC")!)
        _ = engine.end(&state1, now: t0.addingTimeInterval(30))
        try repo1.save(state1)

        // Upsert same session ID and save a newer session
        let (state1Updated, _) = (state1, [EngineEffect]())
        var updated = state1Updated
        let extraEvent = CompletionEvent(sessionId: updated.session.id, targetId: updated.session.targets[0].id, phraseId: phrases[0].id, phraseSnapshot: phrases[0].textAr, count: 5, source: .manual, createdAt: t0.addingTimeInterval(20), timezoneId: "UTC")
        updated.events.append(extraEvent)
        try repo1.save(updated)

        let (state2, _) = try engine.start(plan: plan1, now: t0.addingTimeInterval(1000), timeZone: TimeZone(identifier: "UTC")!)
        try repo1.save(state2)

        let standalone = SessionEngine.manualEventOutsideSession(phrase: phrases[1], count: 12, now: t0.addingTimeInterval(2000), timeZone: TimeZone(identifier: "UTC")!)
        try repo1.appendStandaloneEvent(standalone)

        let customPreset = Preset(name: "My Custom", plan: plan1, sortOrder: 10)
        try repo1.savePreset(customPreset)

        let routine = Routine(presetId: customPreset.id, localStartMinutes: 8 * 60, enabled: true, lastRunLocalDateKey: "2026-12-14")
        try repo1.saveRoutine(routine)

        // Open new instance on same file
        let repo2 = JSONFileRepository(fileURL: fileURL)
        XCTAssertFalse(repo2.recoveredFromCorruption)
        XCTAssertEqual(try repo2.loadCurrentState()?.session.id, state2.session.id)
        let history = try repo2.sessionHistory(limit: 10)
        XCTAssertEqual(history.map(\.session.id), [state2.session.id, state1.session.id])
        XCTAssertEqual(history[1].events.count, 1)
        XCTAssertEqual(try repo2.allEvents().count, 2)
        XCTAssertEqual(try repo2.loadPresets().last?.name, "My Custom")
        XCTAssertEqual(try repo2.loadRoutine(), routine)

        // deleteAllData clears sessions and standalone events, keeps phrases and presets
        try repo2.deleteAllData()
        let repo3 = JSONFileRepository(fileURL: fileURL)
        XCTAssertNil(try repo3.loadCurrentState())
        XCTAssertEqual(try repo3.allEvents(), [])
        XCTAssertEqual(try repo3.loadPhrases().count, 7)
        XCTAssertEqual(try repo3.loadPresets().count, 4)
    }

    func testCorruptFileMovedAsideAndStartsEmpty() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("store.json")
        let corruptPayload = Data("{ not valid json !!!".utf8)
        try corruptPayload.write(to: fileURL)

        let repo = JSONFileRepository(fileURL: fileURL)
        XCTAssertNil(try repo.loadCurrentState())
        XCTAssertTrue(repo.recoveredFromCorruption)
        XCTAssertEqual(try repo.allEvents(), [])
        XCTAssertNil(try repo.loadRoutine())
        XCTAssertEqual(try repo.loadPhrases().count, 7)

        // Original corrupt file was moved aside, not overwritten
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        let contents = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        let moved = try XCTUnwrap(contents.first { $0.lastPathComponent.hasPrefix("store.corrupt-") && $0.pathExtension == "json" })
        XCTAssertEqual(try Data(contentsOf: moved), corruptPayload)
    }

    func testUnknownFutureSchemaVersionThrowsWithoutOverwriting() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("store.json")
        let futureJSON = Data(#"{"schemaVersion": 99, "phrases": [], "presets": [], "sessions": [], "standaloneEvents": []}"#.utf8)
        try futureJSON.write(to: fileURL)

        let repo = JSONFileRepository(fileURL: fileURL)
        XCTAssertThrowsError(try repo.loadCurrentState()) { error in
            XCTAssertEqual(error as? RepositoryError, .unsupportedSchemaVersion(99))
        }
        XCTAssertFalse(repo.recoveredFromCorruption)
        XCTAssertEqual(try Data(contentsOf: fileURL), futureJSON)
    }

    func testDefaultURLAndUserDefaultsHeartbeatStore() {
        let url = JSONFileRepository.defaultURL()
        XCTAssertEqual(url.lastPathComponent, "store.json")
        XCTAssertEqual(url.deletingLastPathComponent().lastPathComponent, "Dhikr")

        let suiteName = "dhikr.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsHeartbeatStore(defaults: defaults)
        XCTAssertNil(store.lastHeartbeat)
        XCTAssertFalse(store.cleanShutdown)

        store.lastHeartbeat = t0
        store.cleanShutdown = true
        XCTAssertEqual(store.lastHeartbeat, t0)
        XCTAssertTrue(store.cleanShutdown)

        store.lastHeartbeat = nil
        XCTAssertNil(store.lastHeartbeat)
    }

    func testSubSecondDatesRoundTripCompactJSONAndLegacyISO8601Decoding() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("store.json")

        let subSecondStart = Date(timeIntervalSince1970: 1_800_000_123.456789)
        let engine = SessionEngine()
        let repo1 = JSONFileRepository(fileURL: fileURL)
        let phrases = try repo1.loadPhrases()
        let plan = Plan(entries: [PlanEntry(phraseId: phrases[0].id, phraseSnapshot: phrases[0].textAr, target: 10)], durationSeconds: 600, batchSize: 5, mode: .grouped)
        var (state, _) = try engine.start(plan: plan, now: subSecondStart, timeZone: TimeZone(identifier: "UTC")!)
        _ = engine.advance(&state, now: subSecondStart.addingTimeInterval(300.125))
        _ = engine.confirm(&state, reminderId: state.reminder!.id, generation: state.reminder!.generation, now: subSecondStart.addingTimeInterval(300.625))
        try repo1.save(state)

        // Compact JSON (no pretty-printed newlines)
        let raw = try String(contentsOf: fileURL, encoding: .utf8)
        XCTAssertFalse(raw.contains("\n"))

        // Sub-second dates round-trip identically
        let repo2 = JSONFileRepository(fileURL: fileURL)
        let loaded = try XCTUnwrap(try repo2.loadCurrentState())
        XCTAssertEqual(loaded, state)
        XCTAssertEqual(loaded.session.startedAt.timeIntervalSince1970, subSecondStart.timeIntervalSince1970, accuracy: 1e-6)

        // Legacy ISO-8601 string dates (both with and without fractional seconds) decode cleanly
        let legacyURL = dir.appendingPathComponent("legacy.json")
        let legacyJSON = """
        {"schemaVersion":1,"phrases":[{"id":"00000000-0000-4000-8000-000000000001","textAr":"A","textEn":"A","isCustom":false,"sortOrder":0,"createdAt":"2026-12-14T10:00:00Z"}],"presets":[],"sessions":[],"standaloneEvents":[{"id":"00000000-0000-4000-8000-000000000099","phraseSnapshot":"A","count":5,"source":"manual","createdAt":"2026-12-14T10:00:00.250Z","timezoneId":"UTC"}]}
        """
        try Data(legacyJSON.utf8).write(to: legacyURL)
        let legacyRepo = JSONFileRepository(fileURL: legacyURL)
        let legacyEvents = try legacyRepo.allEvents()
        XCTAssertEqual(legacyEvents.count, 1)
        XCTAssertEqual(legacyEvents[0].count, 5)
    }

    func testUnreadableFileThrowsReadFailedWithoutMovingFile() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        // Creating a directory at fileURL makes fileExists == true and Data(contentsOf:) fail
        let fileURL = dir.appendingPathComponent("store.json")
        try FileManager.default.createDirectory(at: fileURL, withIntermediateDirectories: true)

        let repo = JSONFileRepository(fileURL: fileURL)
        XCTAssertThrowsError(try repo.loadCurrentState()) { error in
            guard case RepositoryError.readFailed = error else {
                XCTFail("Expected RepositoryError.readFailed, got \(error)")
                return
            }
        }
        XCTAssertFalse(repo.recoveredFromCorruption)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    func testDeletePresetDisablesReferencingRoutineAndHistoryAndEventsQueries() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let repo = JSONFileRepository(fileURL: dir.appendingPathComponent("store.json"))

        let presets = try repo.loadPresets()
        let morning = presets[0]
        let work = presets[1]
        try repo.saveRoutine(Routine(presetId: morning.id, localStartMinutes: 8 * 60, enabled: true))

        // Deleting an unrelated preset keeps routine enabled
        try repo.deletePreset(id: work.id)
        XCTAssertEqual(try repo.loadRoutine()?.enabled, true)

        // Deleting the referenced preset disables the routine
        try repo.deletePreset(id: morning.id)
        XCTAssertEqual(try repo.loadRoutine()?.enabled, false)

        // Multiple sessions + re-save upsert + standalone events + sessionHistory order/limit
        let engine = SessionEngine()
        let phrases = try repo.loadPhrases()
        let plan = Plan(entries: [PlanEntry(phraseId: phrases[0].id, phraseSnapshot: phrases[0].textAr, target: 10)], durationSeconds: 600, batchSize: 5, mode: .grouped)
        var (s1, _) = try engine.start(plan: plan, now: t0, timeZone: TimeZone(identifier: "UTC")!)
        _ = engine.logManual(&s1, targetId: s1.session.targets[0].id, count: 3, now: t0.addingTimeInterval(5))
        try repo.save(s1)
        // Re-save same session with additional event -> must upsert, not duplicate events
        _ = engine.logManual(&s1, targetId: s1.session.targets[0].id, count: 2, now: t0.addingTimeInterval(10))
        try repo.save(s1)

        var (s2, _) = try engine.start(plan: plan, now: t0.addingTimeInterval(100), timeZone: TimeZone(identifier: "UTC")!)
        _ = engine.logManual(&s2, targetId: s2.session.targets[0].id, count: 4, now: t0.addingTimeInterval(110))
        try repo.save(s2)

        let (s3, _) = try engine.start(plan: plan, now: t0.addingTimeInterval(200), timeZone: TimeZone(identifier: "UTC")!)
        try repo.save(s3)

        let standalone = SessionEngine.manualEventOutsideSession(phrase: phrases[1], count: 6, now: t0.addingTimeInterval(300), timeZone: TimeZone(identifier: "UTC")!)
        try repo.appendStandaloneEvent(standalone)

        let all = try repo.allEvents()
        XCTAssertEqual(all.count, 4)
        XCTAssertEqual(all.map(\.count), [3, 2, 4, 6])

        XCTAssertEqual(try repo.sessionHistory(limit: 0).count, 0)
        XCTAssertEqual(try repo.sessionHistory(limit: 2).map(\.session.id), [s3.session.id, s2.session.id])
        XCTAssertEqual(try repo.sessionHistory(limit: 10).map(\.session.id), [s3.session.id, s2.session.id, s1.session.id])

        // deleteAllData clears sessions & events while keeping phrases & remaining presets
        try repo.deleteAllData()
        XCTAssertNil(try repo.loadCurrentState())
        XCTAssertEqual(try repo.allEvents(), [])
        XCTAssertEqual(try repo.loadPhrases().count, 7)
        XCTAssertEqual(try repo.loadPresets().count, 1)
    }
}
