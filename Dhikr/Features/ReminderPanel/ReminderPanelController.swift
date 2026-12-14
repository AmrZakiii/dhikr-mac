import AppKit
import Combine
import SwiftUI

/// Manages the persistent nonactivating reminder panel positioned directly beneath the status bar item.
@MainActor
final class ReminderPanelController {
    private static let panelWidth: CGFloat = 320
    private static let statusItemGap: CGFloat = 6
    private static let screenMargin: CGFloat = 8

    private let env: AppEnvironment
    private var panel: ReminderPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var cancellables: Set<AnyCancellable> = []
    private var screenObserver: NSObjectProtocol?
    private var frameObserver: NSObjectProtocol?
    private var shownRequestId: String?
    private var visibilityGeneration: Int = 0
    private var isStarted = false

    init(env: AppEnvironment) {
        self.env = env
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true

        Publishers.CombineLatest(
            env.coordinator.$state,
            env.settings.$reminderPopupEnabled
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] state, enabled in
            self?.handleStateUpdate(state: state, popupEnabled: enabled)
        }
        .store(in: &cancellables)

        env.settings.$appearance
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.applyAppearanceAndDirection()
            }
            .store(in: &cancellables)

        env.settings.$language
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.applyAppearanceAndDirection()
                self.repositionIfVisible()
            }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.repositionIfVisible()
            }
        }

        handleStateUpdate(state: env.coordinator.state, popupEnabled: env.settings.reminderPopupEnabled)
    }

    func stop() {
        cancellables.removeAll()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let frameObserver {
            NotificationCenter.default.removeObserver(frameObserver)
            self.frameObserver = nil
        }
        visibilityGeneration += 1
        panel?.orderOut(nil)
        shownRequestId = nil
        isStarted = false
    }

    // MARK: - State & Visibility

    private func handleStateUpdate(state: EngineState?, popupEnabled: Bool) {
        let pendingReminder: Reminder? = {
            guard popupEnabled,
                  let state,
                  state.session.state == .active,
                  let reminder = state.reminder,
                  reminder.state == .pending else {
                return nil
            }
            return reminder
        }()

        guard let reminder = pendingReminder else {
            shownRequestId = nil
            hidePanel()
            return
        }

        let requestId = reminder.notificationRequestId
        if shownRequestId != requestId || panel?.isVisible != true {
            shownRequestId = requestId
            showPanel(phrase: reminder.phraseSnapshot)
        } else {
            adjustPanelHeightPreservingTop()
        }
    }

    private func showPanel(phrase: String) {
        let panel = ensurePanel()
        visibilityGeneration += 1
        let expectedGeneration = visibilityGeneration

        applyAppearanceAndDirection()
        repositionPanel()
        panel.ignoresMouseEvents = false

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            if !panel.isVisible {
                panel.alphaValue = 0
            }
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }

        let title = L10n.t("panel.title", "ReminderPanel")
        NSAccessibility.post(
            element: panel,
            notification: .announcementRequested,
            userInfo: [
                .announcement: "\(title): \(phrase)",
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )

        // Re-measure after SwiftUI finishes its layout pass for newly bound reminder text.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.visibilityGeneration == expectedGeneration, self.panel?.isVisible == true else {
                return
            }
            self.repositionPanel()
        }
    }

    private func hidePanel() {
        guard let panel, panel.isVisible else { return }
        panel.ignoresMouseEvents = true
        visibilityGeneration += 1
        let expectedGeneration = visibilityGeneration

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            panel.alphaValue = 0
            panel.orderOut(nil)
        } else {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.visibilityGeneration == expectedGeneration else { return }
                    panel.orderOut(nil)
                }
            })
        }
    }

    // MARK: - Panel Setup & Positioning

    private func ensurePanel() -> ReminderPanel {
        if let existing = panel {
            return existing
        }

        let rootView = AnyView(
            RootEnvironmentContainer(env: env, settings: env.settings) {
                ReminderPanelView()
            }
            .environmentObject(env.coordinator)
            .environmentObject(env.settings)
            .environmentObject(env.notifications)
        )
        let hosting = NSHostingView(rootView: rootView)
        hosting.postsFrameChangedNotifications = true

        let created = ReminderPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: 320),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        created.isFloatingPanel = true
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        created.hidesOnDeactivate = false
        created.isMovableByWindowBackground = true
        created.hasShadow = true
        created.isOpaque = false
        created.backgroundColor = .clear
        created.animationBehavior = .none
        created.isReleasedWhenClosed = false
        created.title = L10n.t("panel.title", "ReminderPanel")
        created.contentView = hosting

        frameObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification,
            object: hosting,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.adjustPanelHeightPreservingTop()
            }
        }

        self.hostingView = hosting
        self.panel = created
        return created
    }

    private func applyAppearanceAndDirection() {
        guard let panel else { return }
        panel.title = L10n.t("panel.title", "ReminderPanel")
        panel.appearance = Self.nsAppearance(for: env.settings.appearance)
        let direction: NSUserInterfaceLayoutDirection = env.settings.language == .ar ? .rightToLeft : .leftToRight
        panel.contentView?.userInterfaceLayoutDirection = direction
    }

    private func repositionIfVisible() {
        guard panel?.isVisible == true else { return }
        repositionPanel()
    }

    private func repositionPanel() {
        guard let panel else { return }
        let size = measuredPanelSize()
        let statusWindow = findStatusItemWindow()
        let screen = statusWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first

        var origin: NSPoint
        if let statusWindow {
            let anchorFrame = statusWindow.frame
            origin = NSPoint(
                x: anchorFrame.midX - size.width / 2,
                y: (anchorFrame.minY - Self.statusItemGap) - size.height
            )
        } else if let visible = screen?.visibleFrame {
            origin = NSPoint(
                x: visible.maxX - size.width - Self.screenMargin,
                y: visible.maxY - size.height - Self.screenMargin
            )
        } else {
            origin = .zero
        }

        origin = clampedOrigin(origin, size: size, on: screen)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.invalidateShadow()
    }

    private func adjustPanelHeightPreservingTop() {
        guard let panel, panel.isVisible else { return }
        let size = measuredPanelSize()
        guard abs(panel.frame.height - size.height) > 1 || abs(panel.frame.width - size.width) > 1 else {
            return
        }
        let currentTop = panel.frame.maxY
        let rawOrigin = NSPoint(x: panel.frame.origin.x, y: currentTop - size.height)
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        let clamped = clampedOrigin(rawOrigin, size: size, on: screen)
        panel.setFrame(NSRect(origin: clamped, size: size), display: true)
        panel.invalidateShadow()
    }

    private func measuredPanelSize() -> NSSize {
        guard let hostingView else {
            return NSSize(width: Self.panelWidth, height: 320)
        }
        hostingView.layoutSubtreeIfNeeded()
        let height = max(120, ceil(hostingView.fittingSize.height))
        return NSSize(width: Self.panelWidth, height: height)
    }

    private func clampedOrigin(_ origin: NSPoint, size: NSSize, on screen: NSScreen?) -> NSPoint {
        guard let visible = screen?.visibleFrame else { return origin }
        let minX = visible.minX + Self.screenMargin
        let maxX = max(minX, visible.maxX - size.width - Self.screenMargin)
        let minY = visible.minY + Self.screenMargin
        let maxY = max(minY, visible.maxY - size.height - Self.screenMargin)
        return NSPoint(
            x: min(max(origin.x, minX), maxX),
            y: min(max(origin.y, minY), maxY)
        )
    }

    private func findStatusItemWindow() -> NSWindow? {
        for window in NSApp.windows {
            let className = String(describing: type(of: window))
            if className.contains("NSStatusBarWindow"),
               findStatusButton(in: window.contentView) != nil {
                return window
            }
        }
        return nil
    }

    private func findStatusButton(in view: NSView?) -> NSStatusBarButton? {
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

private final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
