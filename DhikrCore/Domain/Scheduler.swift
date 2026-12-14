import Foundation

public enum Scheduler {
    public static func confirmed(_ target: SessionTarget, events: [CompletionEvent]) -> Int {
        events.reduce(0) { sum, event in
            event.targetId == target.id ? sum + event.count : sum
        }
    }

    public static func remaining(_ target: SessionTarget, events: [CompletionEvent]) -> Int {
        max(0, target.targetCount - confirmed(target, events: events))
    }

    public static func remainingBatches(session: Session, events: [CompletionEvent]) -> Int {
        let counts = confirmedCountsByTarget(events: events)
        let batchSize = session.effectiveBatchSize
        guard batchSize > 0 else { return 0 }
        return session.targets.reduce(0) { total, target in
            let rem = max(0, target.targetCount - (counts[target.id] ?? 0))
            guard rem > 0 else { return total }
            return total + (rem / batchSize + (rem % batchSize == 0 ? 0 : 1))
        }
    }

    public static func nextBatch(session: Session, events: [CompletionEvent]) -> (targetIndex: Int, count: Int)? {
        let n = session.targets.count
        guard n > 0 else { return nil }

        let counts = confirmedCountsByTarget(events: events)
        let batchSize = session.effectiveBatchSize

        switch session.mode {
        case .grouped:
            for index in 0..<n {
                let target = session.targets[index]
                let rem = max(0, target.targetCount - (counts[target.id] ?? 0))
                if rem > 0 {
                    return (targetIndex: index, count: min(batchSize, rem))
                }
            }
            return nil

        case .smartMix, .single:
            let start = ((session.rotationCursor % n) + n) % n
            for offset in 0..<n {
                let index = (start + offset) % n
                let target = session.targets[index]
                let rem = max(0, target.targetCount - (counts[target.id] ?? 0))
                if rem > 0 {
                    return (targetIndex: index, count: min(batchSize, rem))
                }
            }
            return nil
        }
    }

    public static func rotatedCursor(after index: Int, targetCount: Int) -> Int {
        guard targetCount > 0 else { return 0 }
        return ((index + 1) % targetCount + targetCount) % targetCount
    }

    private static func confirmedCountsByTarget(events: [CompletionEvent]) -> [UUID: Int] {
        var counts: [UUID: Int] = [:]
        for event in events {
            guard let targetId = event.targetId else { continue }
            counts[targetId, default: 0] += event.count
        }
        return counts
    }
}
