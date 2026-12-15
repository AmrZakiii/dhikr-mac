import AppKit
import Combine
import Foundation
import UserNotifications
#if DEBUG
import SwiftUI
#endif

// OWNER: H3. NSApplicationDelegate wiring coordinator lifecycle, notifications, monitor, wake timer, and settings sinks.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let env: AppEnvironment

    private let activityMonitor: ActivityMonitor
    private let wakeTimer: WakeTimer
    private var reminderPanelController: ReminderPanelController?
    private var cancellables: Set<AnyCancellable> = []
    private var activeAppObserver: NSObjectProtocol?
    private var didPrepareForQuit = false
    #if DEBUG
    private var debugPopoverHostingView: NSHostingView<RootEnvironmentContainer<PopoverRootView>>?
    #endif

    override init() {
        let settings = SettingsStore()
        L10n.language = settings.language

        let clock: Clock
        let storeURL: URL
        let heartbeatPrefix: String
        let demoSpeed: Double
        let isDemoMode: Bool

        #if DEBUG
        if let configuredSpeed = DemoConfig.speed {
            let launchTime = Date()
            clock = DemoClock(launchWallTime: launchTime, speed: configuredSpeed)
            storeURL = JSONFileRepository.defaultURL()
                .deletingLastPathComponent()
                .appendingPathComponent("store-demo.json")
            heartbeatPrefix = "dhikr.demo."
            demoSpeed = configuredSpeed
            isDemoMode = true
        } else {
            clock = SystemClock()
            storeURL = JSONFileRepository.defaultURL()
            heartbeatPrefix = "dhikr."
            demoSpeed = 1.0
            isDemoMode = false
        }
        #else
        clock = SystemClock()
        storeURL = JSONFileRepository.defaultURL()
        heartbeatPrefix = "dhikr."
        demoSpeed = 1.0
        isDemoMode = false
        #endif

        let repository = JSONFileRepository(fileURL: storeURL)
        let heartbeatStore = UserDefaultsHeartbeatStore(keyPrefix: heartbeatPrefix)
        let notifications = NotificationService(
            nowProvider: { clock.now() },
            timeScale: demoSpeed
        )
        let wakeTimer = WakeTimer(
            nowProvider: { clock.now() },
            timeScale: demoSpeed
        )
        let coordinator = SessionCoordinator(
            engine: SessionEngine(),
            repository: repository,
            notifier: notifications,
            wake: wakeTimer,
            clock: clock,
            settings: { settings.coordinatorSettings },
            heartbeatStore: heartbeatStore
        )
        let loginItem = LoginItemService()
        let environment = AppEnvironment(
            coordinator: coordinator,
            repository: repository,
            settings: settings,
            notifications: notifications,
            loginItem: loginItem,
            clock: clock,
            windowManager: WindowManager.shared,
            wakeTimer: wakeTimer,
            isDemoMode: isDemoMode,
            demoSpeed: demoSpeed
        )

        notifications.coordinator = coordinator
        notifications.settings = settings
        notifications.configureDelegateAndCategories()
        WindowManager.shared.configure(env: environment)

        self.env = environment
        self.wakeTimer = wakeTimer
        self.activityMonitor = ActivityMonitor(coordinator: coordinator)
        super.init()

        wakeTimer.routineProvider = { [weak environment] in
            environment?.routine
        }
        wakeTimer.onFire = { [weak self] in
            self?.handleWakeOrTimeChange()
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        env.notifications.configureDelegateAndCategories()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        env.coordinator.launch()
        reconcileAndRefreshNotifications()
        env.loginItem.refreshStatus()

        activityMonitor.start()
        wakeTimer.startObservingSystemEvents()
        observeAppActivation()
        wireSettingsObservers()

        let panelController = ReminderPanelController(env: env)
        panelController.start()
        reminderPanelController = panelController

        if !env.settings.onboardingComplete {
            WindowManager.show(.onboarding)
        }

        #if DEBUG
        scheduleDebugPopoverFitIfNeeded()
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        prepareForQuitIfNeeded()
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        reminderPanelController?.stop()
        activityMonitor.stop()
        wakeTimer.stop()
        if let activeAppObserver {
            NotificationCenter.default.removeObserver(activeAppObserver)
            self.activeAppObserver = nil
        }
    }

    // MARK: - Private

    private func handleWakeOrTimeChange() {
        env.coordinator.handleWake()
        env.evaluateRoutine()
        env.notifications.refreshAuthorization()
        wakeTimer.refreshRoutineSchedule()
    }

    private func reconcileAndRefreshNotifications() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let liveIds = await self.env.notifications.fetchLiveRequestIds()
            self.env.coordinator.reconcile(liveRequestIds: liveIds)
            await self.env.notifications.refreshAuthorizationAsync()
            self.env.evaluateRoutine()
        }
    }

    private func observeAppActivation() {
        activeAppObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.env.notifications.refreshAuthorization()
                self?.env.loginItem.refreshStatus()
            }
        }
    }

    private func wireSettingsObservers() {
        let settings = env.settings

        settings.$language
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] language in
                guard let self else { return }
                L10n.language = language
                self.env.notifications.registerCategories()
                self.env.notifications.reschedulePendingIfNeeded()
                self.env.objectWillChange.send()
            }
            .store(in: &cancellables)

        settings.$silent
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.env.notifications.reschedulePendingIfNeeded()
            }
            .store(in: &cancellables)

        settings.$snoozeMinutes
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.env.notifications.registerCategories()
            }
            .store(in: &cancellables)

        Publishers.CombineLatest3(
            settings.$quietHoursEnabled,
            settings.$quietStartMinutes,
            settings.$quietEndMinutes
        )
        .dropFirst()
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.env.coordinator.refreshQuietHours()
        }
        .store(in: &cancellables)

        settings.$displayMode
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.env.objectWillChange.send()
            }
            .store(in: &cancellables)

        settings.$appearance
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.env.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    private func prepareForQuitIfNeeded() {
        guard !didPrepareForQuit else { return }
        didPrepareForQuit = true
        env.coordinator.prepareForQuit()
    }

    #if DEBUG
    private func scheduleDebugPopoverFitIfNeeded() {
        guard ProcessInfo.processInfo.environment["DHIKR_DEBUG_POPOVER_FIT"] != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self else { return }
            let rootView = RootEnvironmentContainer(env: self.env, settings: self.env.settings) {
                PopoverRootView()
            }
            let hostingView = NSHostingView(rootView: rootView)
            self.debugPopoverHostingView = hostingView
            hostingView.setFrameSize(hostingView.fittingSize)
            hostingView.layoutSubtreeIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let hostingView = self?.debugPopoverHostingView else { return }
                hostingView.layoutSubtreeIfNeeded()
                let size = hostingView.fittingSize
                let line = String(format: "POPOVER_FIT width=%.1f height=%.1f", size.width, size.height)
                print(line)
                fflush(stdout)
                NSLog("%@", line)
                self?.debugPopoverHostingView = nil
            }
        }
    }
    #endif
}
