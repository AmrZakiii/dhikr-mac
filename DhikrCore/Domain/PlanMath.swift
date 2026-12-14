import Foundation

public enum PlanError: Error, Equatable, Hashable, Sendable {
    case noPositiveTarget
    case negativeTarget
    case invalidDuration
    case invalidBatchSize
    case emptyPhrase
    case intervalTooShort
    case targetBelowConfirmed(UUID)
}

public enum PlanWarning: Equatable, Hashable, Sendable {
    case frequent(TimeInterval)
}

public struct PlanPreview: Equatable, Hashable, Sendable {
    public var total: Int
    public var batchCount: Int
    public var interval: TimeInterval
    public var warnings: [PlanWarning]
    public var errors: [PlanError]

    public var isValid: Bool { errors.isEmpty }

    public init(
        total: Int,
        batchCount: Int,
        interval: TimeInterval,
        warnings: [PlanWarning],
        errors: [PlanError]
    ) {
        self.total = total
        self.batchCount = batchCount
        self.interval = interval
        self.warnings = warnings
        self.errors = errors
    }
}

public enum SeedPhrases {
    public static let all: [(ar: String, en: String, defaultTarget: Int)] = [
        ("سُبْحَانَ اللَّهِ", "Glory be to Allah", 100),
        ("الْحَمْدُ لِلَّهِ", "Praise be to Allah", 100),
        ("اللَّهُ أَكْبَرُ", "Allah is greatest", 100),
        ("لَا إِلَهَ إِلَّا اللَّهُ", "There is no deity but Allah", 100),
        ("أَسْتَغْفِرُ اللَّهَ", "I seek Allah's forgiveness", 100),
        ("اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ", "O Allah, send blessings upon Muhammad", 50),
        ("لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ", "There is no power or might except through Allah", 50),
    ]

    public static let testimony = "أَشْهَدُ أَنْ لَا إِلَهَ إِلَّا اللَّهُ"
}

public enum PlanMath {
    public static let minDurationSeconds: TimeInterval = 300
    public static let maxDurationSeconds: TimeInterval = 86_400
    public static let minBatchSize: Int = 1
    public static let maxBatchSize: Int = 10_000
    public static let maxTargetCount: Int = 100_000
    public static let defaultMinInterval: TimeInterval = 120
    public static let defaultFrequentFloor: TimeInterval = 15

    public static func validate(_ plan: Plan, allowFrequent: Bool) throws {
        try validate(plan, allowFrequent: allowFrequent, minInterval: defaultMinInterval, frequentFloor: defaultFrequentFloor)
    }

    public static func validate(
        _ plan: Plan,
        allowFrequent: Bool,
        minInterval: TimeInterval,
        frequentFloor: TimeInterval
    ) throws {
        let result = preview(plan, allowFrequent: allowFrequent, minInterval: minInterval, frequentFloor: frequentFloor)
        if let firstError = result.errors.first {
            throw firstError
        }
    }

    public static func preview(_ plan: Plan, allowFrequent: Bool) -> PlanPreview {
        preview(plan, allowFrequent: allowFrequent, minInterval: defaultMinInterval, frequentFloor: defaultFrequentFloor)
    }

    public static func preview(
        _ plan: Plan,
        allowFrequent: Bool,
        minInterval: TimeInterval,
        frequentFloor: TimeInterval
    ) -> PlanPreview {
        var errors: [PlanError] = []
        var warnings: [PlanWarning] = []

        let durationValid = plan.durationSeconds.isFinite
            && plan.durationSeconds >= minDurationSeconds
            && plan.durationSeconds <= maxDurationSeconds
        if !durationValid {
            errors.append(.invalidDuration)
        }

        let effectiveBatch = plan.effectiveBatchSize
        // Cap batchSize to 1...10_000 to prevent overflow and impractical batch counts.
        let batchValid = effectiveBatch >= minBatchSize && effectiveBatch <= maxBatchSize
        if !batchValid {
            errors.append(.invalidBatchSize)
        }

        var hasNegative = false
        var hasEmptyPhrase = false
        var positiveCount = 0
        var total = 0

        // Targets > maxTargetCount (100_000) are rejected with the existing `.negativeTarget`
        // error (no new PlanError cases allowed) to prevent Int overflow in totals/batches.
        for entry in plan.entries {
            if entry.target < 0 || entry.target > maxTargetCount {
                hasNegative = true
                continue
            }
            if entry.target > 0 {
                positiveCount += 1
                total += entry.target
                if entry.phraseSnapshot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    hasEmptyPhrase = true
                }
            }
        }

        if hasNegative {
            errors.append(.negativeTarget)
        }
        if hasEmptyPhrase {
            errors.append(.emptyPhrase)
        }
        if positiveCount == 0 {
            errors.append(.noPositiveTarget)
        }

        let batchCount: Int
        if batchValid && total > 0 {
            batchCount = plan.entries.reduce(0) { sum, entry in
                guard entry.target > 0 else { return sum }
                return sum + (entry.target / effectiveBatch + (entry.target % effectiveBatch == 0 ? 0 : 1))
            }
        } else {
            batchCount = 0
        }

        let interval: TimeInterval
        if durationValid && batchCount > 0 {
            interval = plan.durationSeconds / TimeInterval(batchCount)
            if interval < minInterval {
                warnings.append(.frequent(interval))
            }
            let floor = allowFrequent ? frequentFloor : minInterval
            if interval < floor {
                errors.append(.intervalTooShort)
            }
        } else {
            interval = 0
        }

        return PlanPreview(
            total: total,
            batchCount: batchCount,
            interval: interval,
            warnings: warnings,
            errors: errors
        )
    }
}
