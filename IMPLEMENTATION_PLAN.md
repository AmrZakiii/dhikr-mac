# ذِكْر — Implementation plan

## Environment (2026-12-14)
- macOS 27.0.1, Apple silicon. Xcode was not installed; it is being installed from the App Store.
- The Command Line Tools in place are mismatched (Swift 6.3.3 vs. SDK 27): `swift build` crashes and SwiftData macros are missing.
- Until Xcode is ready, the Foundation-only domain and coordinator code is compiled with
  `swiftc -sdk MacOSX26.5.sdk` and run under a minimal XCTest shim (`scripts/run-domain-tests.sh`).
  The same test files then run under real XCTest via `xcodebuild test`.

## Build without Xcode (current)
The user is away and cannot approve the Xcode download, which needs Apple ID auth. Everything therefore builds
with the installed tools:
- `scripts/build-app.sh`: `swiftc` with the MacOSX26.5 SDK, minimum target macOS 14. It assembles `build/Dhikr.app`
  (Info.plist with `LSUIElement`, `.icns` via `iconutil`, `.lproj` strings) and ad-hoc signs it with `codesign`.
- Persistence: `JSONFileRepository`, a Codable snapshot in `~/Library/Application Support/Dhikr/`, written
  atomically with `Data.write(.atomic)`. It sits behind `DhikrRepository`. SwiftData needs Xcode's macro plugin;
  a `SwiftDataRepository` can be added later with no other changes.
- Tests: XCTest sources run under `scripts/xctest-shim` (`scripts/run-tests.sh`). They are unchanged when moved
  to an Xcode test target.
- Localization: `Resources/{ar,en}.lproj/Localizable.strings`, since String Catalogs need Xcode.

## Architecture
- **DhikrCore** (Foundation only; compiled into the app as sources): pure domain (`Models`, `PlanMath`, `Scheduler`,
  `SessionEngine`), coordinator (`SessionCoordinator`, protocols for clock / notifier / repository / wake
  timer), pure helpers (quiet hours, routine evaluation, history stats), JSON file repository.
- **Dhikr** (app, SwiftUI + AppKit, `LSUIElement`): `MenuBarExtra(.window)` popover, a Settings/History/Plan
  window, onboarding, and service adapters: `UNUserNotificationCenter`, `NSWorkspace` sleep and session
  monitor, `SMAppService.mainApp`, wake timer.
- **DhikrCoreTests** (XCTest, no host app): scheduler, engine, coordinator, persistence, dates.

### Why MenuBarExtra `.window`
- It is native SwiftUI, gives a popover-like translucent panel, and needs no AppKit glue for the main UI.
- AppKit is used only where SwiftUI has gaps: activation policy, opening windows from an accessory app,
  and workspace notifications.

## Key decisions (from spec §5; see docs/CONTRACT.md for exact semantics)
- Session duration is active elapsed time. The budget is persisted as `remainingActiveSeconds` plus an
  anchor; there is no in-memory countdown.
- There is one live logical reminder with a stable UUID. The generation is bumped on snooze or reissue,
  and the notification id is `uuid#generation`.
- The engine is a pure state machine that returns effects. The coordinator persists first, then applies
  notification effects.
- After a crash or a quit, the session is restored paused (`launchRecovery`), anchored at the last
  heartbeat. The user resumes it explicitly.
- Floors: 120 s between reminders by default, and 15 s when the user explicitly accepts a frequent plan.
  The pending window is max(120 s, interval). The final batch has 5 min of grace.
- Sleep, screens asleep and session inactive all go through documented `NSWorkspace` notifications and
  become pause reasons. There is no Focus detection: native delivery respects Focus.
- The custom floating reminder is not shipped in v1. Native notifications only, as the spec's safe
  default.

## Milestones
1. Contract, models and the pure engine with tests. **(in progress, before Xcode)**
2. Coordinator, quiet hours, routine, stats and fakes, with tests. **(before Xcode)**
3. Build script, JSON repository, service adapters and app shell; baseline build, launch and tests.
4. UI: design system, popover, plan editor, onboarding, manual counter, history, presets, settings,
   localization (ar, en).
5. Review (Sonnet), fixes, manual QA on real macOS, README and limitations.
