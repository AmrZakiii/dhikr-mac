Round 2 fixes for YOUR files only (Dhikr/App/* except SnapshotIndex.swift, Dhikr/Services/*, Common.strings, Info.plist). N1/N2 are editing Features/* concurrently — don't touch them. Keep public API (only add). A reviewer found these; fix all:
1. WakeTimer busy loop: in applyWakeSchedule treat any coordinator date <= now as now+5s (demo time) and enforce a real-time floor of 1 s (0.2 s only when demo timeScale > 1). No path may fire faster than that repeatedly.
2. Quit twice: env.quit() must only call NSApp.terminate(nil); applicationShouldTerminate is the single owner of prepareForQuit (guarded).
3. closePopover(): don't use performClose (beeps on non-closable panels); use orderOut/close directly on the MenuBarExtra window only.
4. WindowManager: implement windowWillClose — nil out the onboarding window so it is rebuilt fresh next time (keep reusing main). If onboarding is closed via the close button, set settings.onboardingComplete = true (don't nag every launch; the user can reopen it from Settings ⇒ expose env.openOnboarding which N2 may call).
5. AppDelegate: add applicationShouldTerminateAfterLastWindowClosed → false.
6. Set UNUserNotificationCenter delegate + categories in AppDelegate init (earliest), keep idempotent call in willFinishLaunching.
7. Demo countdown: menu bar countdown must use the coordinator's clock (expose `env.now()` returning coordinator clock time; use it everywhere you compute countdowns).
8. Routine: re-entrancy flag so concurrent evaluations can't start a second flow; if notifications are denied, do NOT start a routine session — publish routineOffer instead (consistent with popover). 
9. Set L10n.language synchronously in SettingsStore.language didSet (and keep the sink for other refresh).
10. NotificationService: log center.add errors via os.Logger (no phrase content) and publish `@Published var lastDeliveryError: String?`; sendTestNotification when not authorized ⇒ publish a status message instead of silently failing (`@Published var testStatus: String?` localized); openPopoverBestEffort must not toggle an already-open popover closed (skip if a MenuBarExtra window is visible).
11. NSApp.activate() (macOS 14 API) instead of deprecated ignoringOtherApps; activate before makeKeyAndOrderFront.
12. Fmt.time: cache DateFormatter per language.
13. Settings language/silent changes: re-schedule the live reminder's notification so body language & sound follow current settings (call into coordinator? NO coordinator API for it — implement in NotificationService by keeping the last scheduled Reminder and re-adding it with the same identifier when language/silent change, only if still pending in the center).
14. scripts are not yours; ignore the AppIcon note.
VERIFY: ./scripts/run-tests.sh (stay green), ./scripts/typecheck-ui.sh, ./scripts/build-app.sh debug — foreground, one at a time, allowed commands only. FINAL REPORT per item.
