import XCTest
@testable import DhikrCore

final class DomainPlanMathTests: XCTestCase {
    func testSeedPhrasesOrderAndTotals() {
        XCTAssertEqual(SeedPhrases.all.count, 7)
        XCTAssertEqual(SeedPhrases.all[0].ar, "سُبْحَانَ اللَّهِ")
        XCTAssertEqual(SeedPhrases.all[0].defaultTarget, 100)
        XCTAssertEqual(SeedPhrases.all[1].ar, "الْحَمْدُ لِلَّهِ")
        XCTAssertEqual(SeedPhrases.all[2].ar, "اللَّهُ أَكْبَرُ")
        XCTAssertEqual(SeedPhrases.all[3].ar, "لَا إِلَهَ إِلَّا اللَّهُ")
        XCTAssertEqual(SeedPhrases.all[4].ar, "أَسْتَغْفِرُ اللَّهَ")
        XCTAssertEqual(SeedPhrases.all[5].ar, "اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ")
        XCTAssertEqual(SeedPhrases.all[5].defaultTarget, 50)
        XCTAssertEqual(SeedPhrases.all[6].ar, "لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ")
        XCTAssertEqual(SeedPhrases.all[6].defaultTarget, 50)
        XCTAssertEqual(SeedPhrases.testimony, "أَشْهَدُ أَنْ لَا إِلَهَ إِلَّا اللَّهُ")

        let total = SeedPhrases.all.reduce(0) { $0 + $1.defaultTarget }
        XCTAssertEqual(total, 600)
    }

    func testSeedPlan600Over480MinutesBatch10() throws {
        let entries = SeedPhrases.all.map {
            PlanEntry(phraseId: nil, phraseSnapshot: $0.ar, target: $0.defaultTarget)
        }
        let plan = Plan(entries: entries, durationSeconds: 480 * 60, batchSize: 10, mode: .grouped)
        let preview = PlanMath.preview(plan, allowFrequent: false)

        XCTAssertEqual(preview.total, 600)
        XCTAssertEqual(preview.batchCount, 60)
        XCTAssertEqual(preview.interval, 480, accuracy: 0.001)
        XCTAssertTrue(preview.warnings.isEmpty)
        XCTAssertTrue(preview.errors.isEmpty)
        XCTAssertNoThrow(try PlanMath.validate(plan, allowFrequent: false))
    }

    func testPlan120Across4Phrases6HoursBatch5() throws {
        let entries = SeedPhrases.all.prefix(4).map {
            PlanEntry(phraseId: nil, phraseSnapshot: $0.ar, target: 30)
        }
        let plan = Plan(entries: entries, durationSeconds: 6 * 3600, batchSize: 5, mode: .smartMix)
        let preview = PlanMath.preview(plan, allowFrequent: false)

        XCTAssertEqual(preview.total, 120)
        XCTAssertEqual(preview.batchCount, 24)
        XCTAssertEqual(preview.interval, 900, accuracy: 0.001)
        XCTAssertTrue(preview.warnings.isEmpty)
        XCTAssertTrue(preview.errors.isEmpty)
    }

    func testNonDivisiblePreview12And7Batch5() {
        let entries = [
            PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 12),
            PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[1].ar, target: 7),
        ]
        let plan = Plan(entries: entries, durationSeconds: 3600, batchSize: 5, mode: .grouped)
        let preview = PlanMath.preview(plan, allowFrequent: false)

        XCTAssertEqual(preview.total, 19)
        XCTAssertEqual(preview.batchCount, 5)
        XCTAssertEqual(preview.interval, 720, accuracy: 0.001)
        XCTAssertTrue(preview.errors.isEmpty)
    }

    func testZeroTargetsExcludedFromPreviewAndValidation() throws {
        let entries = [
            PlanEntry(phraseId: nil, phraseSnapshot: "", target: 0),
            PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 20),
            PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[1].ar, target: 0),
        ]
        let plan = Plan(entries: entries, durationSeconds: 1800, batchSize: 5, mode: .grouped)
        let preview = PlanMath.preview(plan, allowFrequent: false)

        XCTAssertEqual(preview.total, 20)
        XCTAssertEqual(preview.batchCount, 4)
        XCTAssertEqual(preview.interval, 450, accuracy: 0.001)
        XCTAssertTrue(preview.errors.isEmpty)
        XCTAssertNoThrow(try PlanMath.validate(plan, allowFrequent: false))
    }

    func testValidationRejectsEachPlanError() {
        let validEntry = PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 10)

        // noPositiveTarget
        let noPos = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 0)],
            durationSeconds: 1800,
            batchSize: 5,
            mode: .grouped
        )
        XCTAssertThrowsError(try PlanMath.validate(noPos, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .noPositiveTarget)
        }

        // empty entries also yields noPositiveTarget
        let emptyEntries = Plan(entries: [], durationSeconds: 1800, batchSize: 5, mode: .grouped)
        XCTAssertThrowsError(try PlanMath.validate(emptyEntries, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .noPositiveTarget)
        }

        // negativeTarget
        let neg = Plan(
            entries: [validEntry, PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[1].ar, target: -1)],
            durationSeconds: 1800,
            batchSize: 5,
            mode: .grouped
        )
        XCTAssertThrowsError(try PlanMath.validate(neg, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .negativeTarget)
        }

        // invalidDuration (too short & too long & NaN)
        let tooShort = Plan(entries: [validEntry], durationSeconds: 299, batchSize: 1, mode: .grouped)
        XCTAssertThrowsError(try PlanMath.validate(tooShort, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .invalidDuration)
        }
        let tooLong = Plan(entries: [validEntry], durationSeconds: 86_401, batchSize: 1, mode: .grouped)
        XCTAssertThrowsError(try PlanMath.validate(tooLong, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .invalidDuration)
        }
        let nanDur = Plan(entries: [validEntry], durationSeconds: .nan, batchSize: 1, mode: .grouped)
        XCTAssertThrowsError(try PlanMath.validate(nanDur, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .invalidDuration)
        }

        // boundary durations 300 and 86_400 are valid
        let minDur = Plan(entries: [PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 2)], durationSeconds: 300, batchSize: 1, mode: .grouped)
        XCTAssertNoThrow(try PlanMath.validate(minDur, allowFrequent: false))
        let maxDur = Plan(entries: [validEntry], durationSeconds: 86_400, batchSize: 1, mode: .grouped)
        XCTAssertNoThrow(try PlanMath.validate(maxDur, allowFrequent: false))

        // invalidBatchSize
        let badBatch = Plan(entries: [validEntry], durationSeconds: 1800, batchSize: 0, mode: .grouped)
        XCTAssertThrowsError(try PlanMath.validate(badBatch, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .invalidBatchSize)
        }
        // single mode ignores batchSize and forces 1
        let singleZeroBatch = Plan(entries: [validEntry], durationSeconds: 1800, batchSize: 0, mode: .single)
        XCTAssertNoThrow(try PlanMath.validate(singleZeroBatch, allowFrequent: false))

        // emptyPhrase
        let blankPhrase = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: "   \n\t ", target: 5)],
            durationSeconds: 1800,
            batchSize: 5,
            mode: .grouped
        )
        XCTAssertThrowsError(try PlanMath.validate(blankPhrase, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .emptyPhrase)
        }

        // intervalTooShort (< 120 without allowFrequent; >= 15 allowed with allowFrequent; < 15 always rejected)
        // 10 batches in 600s -> 60s interval
        let frequent60 = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 10)],
            durationSeconds: 600,
            batchSize: 1,
            mode: .grouped
        )
        let previewDenied = PlanMath.preview(frequent60, allowFrequent: false)
        XCTAssertEqual(previewDenied.warnings, [.frequent(60)])
        XCTAssertEqual(previewDenied.errors, [.intervalTooShort])
        XCTAssertThrowsError(try PlanMath.validate(frequent60, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .intervalTooShort)
        }

        let previewAllowed = PlanMath.preview(frequent60, allowFrequent: true)
        XCTAssertEqual(previewAllowed.warnings, [.frequent(60)])
        XCTAssertTrue(previewAllowed.errors.isEmpty)
        XCTAssertNoThrow(try PlanMath.validate(frequent60, allowFrequent: true))

        // 30 batches in 300s -> 10s interval (< 15s even with allowFrequent)
        let tooFast = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 30)],
            durationSeconds: 300,
            batchSize: 1,
            mode: .grouped
        )
        XCTAssertThrowsError(try PlanMath.validate(tooFast, allowFrequent: true)) { err in
            XCTAssertEqual(err as? PlanError, .intervalTooShort)
        }
    }

    func testBatchAndTargetCapsAndIntMaxDoNotTrap() {
        let validEntry = PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 100_000)

        // Boundary valid caps: batch 10_000, target 100_000
        let atCaps = Plan(entries: [validEntry], durationSeconds: 3600, batchSize: 10_000, mode: .grouped)
        let atCapsPreview = PlanMath.preview(atCaps, allowFrequent: false)
        XCTAssertTrue(atCapsPreview.errors.isEmpty)
        XCTAssertEqual(atCapsPreview.batchCount, 10)
        XCTAssertNoThrow(try PlanMath.validate(atCaps, allowFrequent: false))

        // Batch > 10_000 -> .invalidBatchSize
        let overBatch = Plan(entries: [validEntry], durationSeconds: 3600, batchSize: 10_001, mode: .grouped)
        XCTAssertThrowsError(try PlanMath.validate(overBatch, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .invalidBatchSize)
        }

        // Target > 100_000 -> .negativeTarget
        let overTarget = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 100_001)],
            durationSeconds: 3600,
            batchSize: 10,
            mode: .grouped
        )
        XCTAssertThrowsError(try PlanMath.validate(overTarget, allowFrequent: false)) { err in
            XCTAssertEqual(err as? PlanError, .negativeTarget)
        }

        // Int.max batch and Int.max target -> errors without overflow trap
        let intMaxPlan = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: Int.max)],
            durationSeconds: 3600,
            batchSize: Int.max,
            mode: .grouped
        )
        let intMaxPreview = PlanMath.preview(intMaxPlan, allowFrequent: false)
        XCTAssertTrue(intMaxPreview.errors.contains(.invalidBatchSize))
        XCTAssertTrue(intMaxPreview.errors.contains(.negativeTarget))
        XCTAssertEqual(intMaxPreview.batchCount, 0)

        // Single mode ignores batchSize Int.max (effectiveBatchSize == 1)
        let singleMaxBatch = Plan(
            entries: [PlanEntry(phraseId: nil, phraseSnapshot: SeedPhrases.all[0].ar, target: 10)],
            durationSeconds: 3600,
            batchSize: Int.max,
            mode: .single
        )
        XCTAssertNoThrow(try PlanMath.validate(singleMaxBatch, allowFrequent: false))
    }
}
