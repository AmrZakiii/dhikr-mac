import AppKit
import Foundation
import os
import UserNotifications

// OWNER: H3. Real UNUserNotificationCenter implementation per docs/CONTRACT.md.
enum NotificationAuth: Equatable { case notDetermined, denied, authorized, provisional }

@MainActor
final class NotificationService: NSObject, ObservableObject, NotificationScheduling, UNUserNotificationCenterDelegate {
    nonisolated static let reminderCategoryId = "DHIKR_REMINDER"
    nonisolated static let testCategoryId = "DHIKR_TEST"
    nonisolated static let doneActionId = "DHIKR_DONE"
    nonisolated static let snoozeActionId = "DHIKR_SNOOZE"

    private nonisolated static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "app.dhikr.mac",
        category: "notifications"
    )

    @Published var authorization: NotificationAuth = .notDetermined
    @Published var lastDeliveryError: String?
    @Published var testStatus: String?

    weak var coordinator: SessionCoordinator?
    weak var settings: SettingsStore?

    private let nowProvider: @Sendable () -> Date
    private let timeScale: Double
    private let reminderLock = NSLock()
    nonisolated(unsafe) private var lastScheduledReminder: Reminder?

    init(
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        timeScale: Double = 1.0
    ) {
        self.nowProvider = nowProvider
        self.timeScale = max(1.0, timeScale)
        super.init()
    }

    private nonisolated var notificationCenter: UNUserNotificationCenter? {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        return UNUserNotificationCenter.current()
    }

    /// Idempotent setup; called in `AppDelegate.init` (earliest) and `applicationWillFinishLaunching`.
    func configureDelegateAndCategories() {
        guard let center = notificationCenter else { return }
        center.delegate = self
        registerCategories()
    }

    func registerCategories() {
        guard let center = notificationCenter else { return }
        let snoozeMinutes = settings?.snoozeMinutes ?? 5

        let doneAction = UNNotificationAction(
            identifier: Self.doneActionId,
            title: L10n.t("notification.action.done", "Common"),
            options: []
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.snoozeActionId,
            title: Fmt.snoozeActionTitle(minutes: snoozeMinutes),
            options: []
        )
        let reminderCategory = UNNotificationCategory(
            identifier: Self.reminderCategoryId,
            actions: [doneAction, snoozeAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        let testCategory = UNNotificationCategory(
            identifier: Self.testCategoryId,
            actions: [],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([reminderCategory, testCategory])
    }

    func requestAuthorization() async -> Bool {
        guard let center = notificationCenter else { return false }
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            await refreshAuthorizationAsync()
            return granted
        } catch {
            Self.logger.error("Notification authorization request failed: \(error.localizedDescription, privacy: .public)")
            await refreshAuthorizationAsync()
            return false
        }
    }

    func refreshAuthorization() {
        Task { @MainActor [weak self] in
            await self?.refreshAuthorizationAsync()
        }
    }

    @discardableResult
    func refreshAuthorizationAsync() async -> NotificationAuth {
        guard let center = notificationCenter else { return authorization }
        let notifSettings = await center.notificationSettings()
        let mapped = Self.mapAuthorizationStatus(notifSettings.authorizationStatus)
        let previous = authorization
        authorization = mapped

        if mapped == .denied && (previous != .denied || coordinator?.state?.session.state == .active) {
            coordinator?.notificationAuthorizationChanged(false)
        }
        return mapped
    }

    func fetchLiveRequestIds() async -> Set<String> {
        guard let center = notificationCenter else { return [] }
        async let pending = center.pendingNotificationRequests()
        async let delivered = center.deliveredNotifications()
        let pendingIds = await pending.map(\.identifier)
        let deliveredIds = await delivered.map(\.request.identifier)
        return Set(pendingIds).union(deliveredIds)
    }

    func openSystemSettings() {
        let bundleId = Bundle.main.bundleIdentifier ?? "app.dhikr.mac"
        let encodedId = bundleId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? bundleId
        let urls = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(encodedId)",
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]
        for raw in urls {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    func sendTestNotification() {
        guard authorization == .authorized || authorization == .provisional else {
            testStatus = L10n.t("notification.test.not_authorized", "Common")
            return
        }
        guard let center = notificationCenter else {
            testStatus = L10n.t("notification.test.not_authorized", "Common")
            return
        }

        testStatus = nil
        let content = UNMutableNotificationContent()
        content.title = L10n.t("app.name", "Common")
        content.subtitle = ""
        content.body = L10n.t("notification.test.body", "Common")
        content.categoryIdentifier = Self.testCategoryId
        content.interruptionLevel = .active
        let isSilent = settings?.silent ?? false
        content.sound = isSilent ? nil : .default

        let requestId = "test-\(UUID().uuidString)"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: requestId,
            content: content,
            trigger: trigger
        )
        center.add(request) { [weak self] error in
            if let error {
                let message = error.localizedDescription
                Self.logger.error("Failed to schedule test notification id=\(requestId, privacy: .public): \(message, privacy: .public)")
                Task { @MainActor [weak self] in
                    self?.lastDeliveryError = message
                    self?.testStatus = L10n.t("notification.test.failed", "Common", message)
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.lastDeliveryError = nil
                    self?.testStatus = L10n.t("notification.test.sent", "Common")
                }
            }
        }
    }

    /// Re-schedules the last scheduled reminder with updated language/sound only if it is still pending.
    func reschedulePendingIfNeeded() {
        guard let candidate = readLastScheduledReminder(),
              let center = notificationCenter else {
            return
        }
        let silent = settings?.silent ?? false
        Task { @MainActor [weak self] in
            guard let self else { return }
            let pending = await center.pendingNotificationRequests()
            guard pending.contains(where: { $0.identifier == candidate.notificationRequestId }) else {
                return
            }
            guard let latest = self.readLastScheduledReminder(),
                  latest.notificationRequestId == candidate.notificationRequestId else {
                return
            }
            self.schedule(latest, silent: silent)
        }
    }

    nonisolated func schedule(_ reminder: Reminder, silent: Bool) {
        storeLastScheduledReminder(reminder)
        guard let center = notificationCenter else { return }

        let content = UNMutableNotificationContent()
        content.title = L10n.t("app.name", "Common")
        content.subtitle = ""
        content.body = "\(reminder.phraseSnapshot)\n\(Fmt.timesPhrase(reminder.count))"
        content.categoryIdentifier = Self.reminderCategoryId
        content.threadIdentifier = reminder.sessionId.uuidString
        content.interruptionLevel = .active
        content.sound = silent ? nil : .default
        content.userInfo = ["requestId": reminder.notificationRequestId]

        let rawDelay = reminder.dueAt.timeIntervalSince(nowProvider())
        let scaledDelay = rawDelay / timeScale
        let interval = max(1.0, scaledDelay)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
            identifier: reminder.notificationRequestId,
            content: content,
            trigger: trigger
        )
        center.add(request) { [weak self] error in
            if let error {
                let message = error.localizedDescription
                Self.logger.error("Failed to schedule notification id=\(reminder.notificationRequestId, privacy: .public): \(message, privacy: .public)")
                Task { @MainActor [weak self] in
                    self?.lastDeliveryError = message
                }
            } else {
                Task { @MainActor [weak self] in
                    self?.lastDeliveryError = nil
                }
            }
        }
    }

    nonisolated func cancel(requestIds: [String]) {
        guard !requestIds.isEmpty else { return }
        clearLastScheduledReminder(matching: requestIds)
        guard let center = notificationCenter else { return }
        center.removePendingNotificationRequests(withIdentifiers: requestIds)
        center.removeDeliveredNotifications(withIdentifiers: requestIds)
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        Task { @MainActor [weak self] in
            let silent = self?.settings?.silent ?? false
            let options: UNNotificationPresentationOptions = silent ? [.banner, .list] : [.banner, .list, .sound]
            completionHandler(options)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        let categoryId = content.categoryIdentifier
        let requestId = (content.userInfo["requestId"] as? String) ?? response.notification.request.identifier
        let actionId = response.actionIdentifier

        Task { @MainActor [weak self] in
            if categoryId == Self.testCategoryId || requestId.hasPrefix("test-") {
                if actionId == UNNotificationDefaultActionIdentifier {
                    self?.openPopoverBestEffort()
                }
                completionHandler()
                return
            }

            switch actionId {
            case Self.doneActionId:
                _ = self?.coordinator?.confirm(requestId: requestId)
            case Self.snoozeActionId:
                _ = self?.coordinator?.snooze(requestId: requestId, minutes: nil)
            case UNNotificationDefaultActionIdentifier:
                self?.openPopoverBestEffort()
            case UNNotificationDismissActionIdentifier:
                break
            default:
                break
            }
            completionHandler()
        }
    }

    // MARK: - Helpers

    private nonisolated func storeLastScheduledReminder(_ reminder: Reminder) {
        reminderLock.lock()
        lastScheduledReminder = reminder
        reminderLock.unlock()
    }

    private nonisolated func readLastScheduledReminder() -> Reminder? {
        reminderLock.lock()
        let value = lastScheduledReminder
        reminderLock.unlock()
        return value
    }

    private nonisolated func clearLastScheduledReminder(matching requestIds: [String]) {
        reminderLock.lock()
        if let last = lastScheduledReminder, requestIds.contains(last.notificationRequestId) {
            lastScheduledReminder = nil
        }
        reminderLock.unlock()
    }

    private func openPopoverBestEffort() {
        let popoverAlreadyVisible = NSApp.windows.contains { window in
            guard window.isVisible, !WindowManager.shared.isManagedWindow(window) else { return false }
            let className = String(describing: type(of: window))
            guard !className.contains("NSStatusBarWindow") else { return false }
            return className.contains("MenuBarExtra")
                || className.contains("Popover")
                || window.level.rawValue >= NSWindow.Level.popUpMenu.rawValue
        }
        if popoverAlreadyVisible {
            NSApp.activate()
            return
        }

        for window in NSApp.windows {
            let className = String(describing: type(of: window))
            if className.contains("NSStatusBarWindow"),
               let button = findStatusButton(in: window.contentView) {
                NSApp.activate()
                button.performClick(nil)
                return
            }
        }
    }

    private func findStatusButton(in view: NSView?) -> NSButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton {
            return button
        }
        for subview in view.subviews {
            if let found = findStatusButton(in: subview) {
                return found
            }
        }
        return nil
    }

    private static func mapAuthorizationStatus(_ status: UNAuthorizationStatus) -> NotificationAuth {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .authorized:
            return .authorized
        case .provisional:
            return .provisional
        case .ephemeral:
            return .provisional
        @unknown default:
            return .notDetermined
        }
    }
}
