import AppKit
import Combine
import SwiftUI

// OWNER: H3. AppKit-managed windows for accessory app reliability per docs/CONTRACT.md.
enum AppWindowID: Equatable {
    case main
    case onboarding
}

/// Shared root modifier container used by AppKit-hosted windows and the MenuBarExtra popover.
struct RootEnvironmentContainer<Content: View>: View {
    @ObservedObject var env: AppEnvironment
    @ObservedObject var settings: SettingsStore
    private let content: Content

    init(env: AppEnvironment, settings: SettingsStore, @ViewBuilder content: () -> Content) {
        self.env = env
        self.settings = settings
        self.content = content()
    }

    var body: some View {
        content
            .environmentObject(env)
            .environment(\.layoutDirection, settings.layoutDirection)
            .environment(\.locale, settings.locale)
            .preferredColorScheme(settings.colorScheme)
    }
}

@MainActor
final class WindowManager: NSObject, NSWindowDelegate {
    static let shared = WindowManager()

    private weak var env: AppEnvironment?
    private var mainWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    func configure(env: AppEnvironment) {
        self.env = env
        cancellables.removeAll()

        env.settings.$appearance
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] appearance in
                self?.applyAppearance(appearance)
            }
            .store(in: &cancellables)

        env.settings.$language
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshWindowTitles()
            }
            .store(in: &cancellables)
    }

    static func show(_ id: AppWindowID) {
        shared.show(id)
    }

    func show(_ id: AppWindowID, env overrideEnv: AppEnvironment? = nil) {
        guard let targetEnv = overrideEnv ?? env else { return }
        if self.env == nil {
            configure(env: targetEnv)
        }

        let window = window(for: id, env: targetEnv)
        window.appearance = Self.nsAppearance(for: targetEnv.settings.appearance)
        window.title = L10n.t("app.name", "Common")
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // macOS 14+ cooperative activation can refuse to activate an accessory app that was not
        // launched by a user click; the window must still become visible above other apps.
        window.orderFrontRegardless()
    }

    func close(_ id: AppWindowID) {
        switch id {
        case .main:
            mainWindow?.close()
        case .onboarding:
            onboardingWindow?.close()
        }
    }

    func isManagedWindow(_ window: NSWindow) -> Bool {
        window === mainWindow || window === onboardingWindow
    }

    func windowWillClose(_ notification: Notification) {
        guard let closingWindow = notification.object as? NSWindow else { return }
        if closingWindow === onboardingWindow {
            onboardingWindow = nil
            if let env, !env.settings.onboardingComplete {
                env.settings.onboardingComplete = true
            }
        }
    }

    // MARK: - Private

    private func window(for id: AppWindowID, env: AppEnvironment) -> NSWindow {
        switch id {
        case .main:
            if let existing = mainWindow {
                return existing
            }
            let root = RootEnvironmentContainer(env: env, settings: env.settings) {
                MainWindowView()
            }
            let controller = NSHostingController(rootView: root)
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 760, height: 640))
            window.minSize = NSSize(width: 720, height: 600)
            window.isReleasedWhenClosed = false
            window.titleVisibility = .visible
            window.delegate = self
            window.center()
            mainWindow = window
            return window

        case .onboarding:
            if let existing = onboardingWindow {
                return existing
            }
            let root = RootEnvironmentContainer(env: env, settings: env.settings) {
                OnboardingView()
            }
            let controller = NSHostingController(rootView: root)
            let window = NSWindow(contentViewController: controller)
            window.styleMask = [.titled, .closable, .resizable]
            window.setContentSize(NSSize(width: 560, height: 560))
            window.minSize = NSSize(width: 500, height: 500)
            window.isReleasedWhenClosed = false
            window.titleVisibility = .visible
            window.delegate = self
            window.center()
            onboardingWindow = window
            return window
        }
    }

    private func applyAppearance(_ appearance: AppAppearance) {
        let nsAppAppearance = Self.nsAppearance(for: appearance)
        mainWindow?.appearance = nsAppAppearance
        onboardingWindow?.appearance = nsAppAppearance
    }

    private func refreshWindowTitles() {
        let title = L10n.t("app.name", "Common")
        mainWindow?.title = title
        onboardingWindow?.title = title
    }

    private static func nsAppearance(for appearance: AppAppearance) -> NSAppearance? {
        switch appearance {
        case .system:
            return nil
        case .light:
            return NSAppearance(named: .aqua)
        case .dark:
            return NSAppearance(named: .darkAqua)
        }
    }
}
