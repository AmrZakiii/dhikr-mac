import Foundation

#if DEBUG
/// Accelerated clock used only in DEBUG builds when `DHIKR_DEMO_SPEED` is set.
struct DemoClock: Clock, Sendable {
    let launchWallTime: Date
    let speed: Double

    init(launchWallTime: Date = Date(), speed: Double) {
        self.launchWallTime = launchWallTime
        self.speed = max(1.0, speed)
    }

    func now() -> Date {
        let elapsed = max(0, Date().timeIntervalSince(launchWallTime))
        return launchWallTime.addingTimeInterval(elapsed * speed)
    }
}

enum DemoConfig {
    static var speed: Double? {
        guard let raw = ProcessInfo.processInfo.environment["DHIKR_DEMO_SPEED"],
              let value = Double(raw),
              value.isFinite,
              value > 0 else {
            return nil
        }
        return value
    }
}
#endif
