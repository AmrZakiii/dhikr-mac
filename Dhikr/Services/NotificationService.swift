import Foundation
import UserNotifications

// OWNER: H3. Scaffold stub by lead — implement per docs/CONTRACT.md.
enum NotificationAuth: Equatable { case notDetermined, denied, authorized, provisional }

@MainActor
final class NotificationService: NSObject, ObservableObject, NotificationScheduling {
    @Published var authorization: NotificationAuth = .notDetermined
    weak var coordinator: SessionCoordinator?
    func requestAuthorization() async -> Bool { false }
    func refreshAuthorization() {}
    func openSystemSettings() {}
    func sendTestNotification() {}
    func schedule(_ reminder: Reminder, silent: Bool) {}
    func cancel(requestIds: [String]) {}
}
