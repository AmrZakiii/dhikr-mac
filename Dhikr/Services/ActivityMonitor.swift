import AppKit
import Foundation

// OWNER: H3. Monitors documented NSWorkspace sleep/wake/session notifications (no private APIs).
@MainActor
final class ActivityMonitor {
    private weak var coordinator: SessionCoordinator?
    private var tokens: [NSObjectProtocol] = []

    init(coordinator: SessionCoordinator) {
        self.coordinator = coordinator
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for token in tokens {
            center.removeObserver(token)
        }
    }

    func start() {
        guard tokens.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter

        let mappings: [(NSNotification.Name, @MainActor (SessionCoordinator) -> Void)] = [
            (NSWorkspace.willSleepNotification, { $0.systemWillSleep() }),
            (NSWorkspace.didWakeNotification, { $0.systemDidWake() }),
            (NSWorkspace.screensDidSleepNotification, { $0.systemWillSleep() }),
            (NSWorkspace.screensDidWakeNotification, { $0.systemDidWake() }),
            (NSWorkspace.sessionDidResignActiveNotification, { $0.sessionResignedActive() }),
            (NSWorkspace.sessionDidBecomeActiveNotification, { $0.sessionBecameActive() })
        ]

        for (name, handler) in mappings {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let coordinator = self?.coordinator else { return }
                    handler(coordinator)
                }
            }
            tokens.append(token)
        }
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for token in tokens {
            center.removeObserver(token)
        }
        tokens.removeAll()
    }
}
