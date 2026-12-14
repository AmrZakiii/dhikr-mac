import Foundation
import ServiceManagement

// OWNER: H3. Scaffold stub by lead.
enum LoginItemStatus: Equatable { case enabled, disabled, requiresApproval, unavailable }

@MainActor
final class LoginItemService: ObservableObject {
    @Published var status: LoginItemStatus = .disabled
    func setEnabled(_ enabled: Bool) {}
    func openLoginItemsSettings() {}
}
