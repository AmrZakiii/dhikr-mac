import Foundation
import ServiceManagement

// OWNER: H3. Real SMAppService.mainApp implementation per docs/CONTRACT.md.
enum LoginItemStatus: Equatable { case enabled, disabled, requiresApproval, unavailable }

@MainActor
final class LoginItemService: ObservableObject {
    @Published var status: LoginItemStatus = .disabled
    @Published var lastError: String?

    init() {
        refreshStatus()
    }

    func refreshStatus() {
        status = Self.mapStatus(SMAppService.mainApp.status)
    }

    func setEnabled(_ enabled: Bool) {
        lastError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            lastError = error.localizedDescription
        }
        refreshStatus()
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private static func mapStatus(_ smStatus: SMAppService.Status) -> LoginItemStatus {
        switch smStatus {
        case .enabled:
            return .enabled
        case .notRegistered:
            return .disabled
        case .requiresApproval:
            return .requiresApproval
        case .notFound:
            return .unavailable
        @unknown default:
            return .unavailable
        }
    }
}
