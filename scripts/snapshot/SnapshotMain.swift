// Renders app views to PNG for visual QA (no Xcode needed). Built by scripts/snapshot.sh with -D SNAPSHOT.
// Uses an in-memory repository + fixed clock; fixtures live in Dhikr/Features/**/<Folder>Snapshots.swift files (unique file names!)
// which register `SnapshotRegistry.add("name") { env in AnyView(...) }` inside `#if SNAPSHOT`.
#if SNAPSHOT
import SwiftUI
import AppKit

@MainActor enum SnapshotRegistry {
    static var items: [(name: String, size: CGSize, make: (AppEnvironment) -> AnyView, setup: (AppEnvironment) -> Void)] = []
    static func add(_ name: String, size: CGSize = CGSize(width: 360, height: 640),
                    setup: @escaping (AppEnvironment) -> Void = { _ in },
                    _ make: @escaping (AppEnvironment) -> AnyView) { items.append((name, size, make, setup)) }
}

final class SnapNotifier: NotificationScheduling { func schedule(_ r: Reminder, silent: Bool) {}; func cancel(requestIds: [String]) {} }
final class SnapWake: WakeScheduling { func scheduleWake(at date: Date?) {} }
final class SnapHeartbeat: HeartbeatStore { var lastHeartbeat: Date?; var cleanShutdown = true }
struct SnapClock: Clock { let t: Date; func now() -> Date { t } }

@MainActor func makeSnapshotEnv(lang: AppLanguage) -> AppEnvironment {
    let repo = InMemoryRepository()
    let defaults = UserDefaults(suiteName: "dhikr.snapshot.\(UUID().uuidString)")!
    let settings = SettingsStore(defaults: defaults)
    settings.language = lang
    L10n.language = lang
    let coordinator = SessionCoordinator(repository: repo, notifier: SnapNotifier(), wake: SnapWake(),
                                         clock: SnapClock(t: snapshotNow), settings: { settings.coordinatorSettings },
                                         heartbeatStore: SnapHeartbeat())
    return AppEnvironment(coordinator: coordinator, repository: repo, settings: settings,
                          notifications: NotificationService(), loginItem: LoginItemService())
}
let snapshotNow = Date(timeIntervalSince1970: 1_797_240_000) // fixed

@main struct SnapshotMain {
    @MainActor static func main() {
        _ = NSApplication.shared
        let args = CommandLine.arguments
        let outDir = args.count > 1 ? args[1] : "build/snapshots"
        let filter = args.count > 2 ? args[2] : ""
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
        registerAllSnapshots()
        for item in SnapshotRegistry.items where filter.isEmpty || item.name.contains(filter) {
            for lang in AppLanguage.allCases {
                for scheme in [ColorScheme.light, .dark] {
                    let env = makeSnapshotEnv(lang: lang)
                    item.setup(env)
                    let view = item.make(env)
                        .environmentObject(env)
                        .environment(\.layoutDirection, env.settings.layoutDirection)
                        .environment(\.locale, env.settings.locale)
                        .environment(\.colorScheme, scheme)
                        .frame(width: item.size.width, height: item.size.height)
                        .background(scheme == .dark ? Color(red: 0.11, green: 0.11, blue: 0.12) : Color(red: 0.96, green: 0.95, blue: 0.92))
                    NSApp.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
                    let r = ImageRenderer(content: view); r.scale = 2
                    guard let img = r.cgImage else { print("FAILED", item.name); continue }
                    let rep = NSBitmapImageRep(cgImage: img)
                    let path = "\(outDir)/\(item.name)-\(lang.rawValue)-\(scheme == .dark ? "dark" : "light").png"
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    print("wrote", path)
                }
            }
        }
    }
}
#endif
