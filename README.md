# ذِكْر — Dhikr for Mac

**ذِكْر (Dhikr)** is a calm, Arabic-first, native macOS menu-bar application that helps you remember to recite dhikr during normal Mac use. You choose your phrases, set a personal target for each phrase, and pick a session duration; Dhikr distributes small recitation batches across your active time and delivers gentle native notifications with one-click confirmation. A confirmation records only what you explicitly confirm reciting — progress is never inferred from elapsed time, notification delivery, dismissal, or speech. Personal targets and routine labels are organizational examples, not religious prescriptions.

## Privacy

- **Local-first and completely offline:** No account, network connection, cloud sync, AI, analytics, telemetry, subscriptions, or advertising.
- **Minimal privileges:** Requests only macOS User Notifications (and optional Launch at Login). No networking, microphone, speech recognition, accessibility, or private API entitlements.
- **On-device storage:** Session history, phrases, presets, and routine configuration are stored locally at `~/Library/Application Support/Dhikr/store.json`. Preferences are stored in `UserDefaults` under `app.dhikr.mac`. Standard macOS filesystem and backup protections apply.

## Requirements

- **macOS 14.0+** (`LSMinimumSystemVersion` = `14.0`)
- **Apple silicon or Intel**: the build is a universal binary (`arm64` + `x86_64`). Set `DHIKR_ARCHS=arm64` for a faster single-architecture build.
- **Build tools (no Xcode required):** Apple Command Line Tools (`swiftc`, `iconutil`, `codesign`) with SDK `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` (override with `DHIKR_SDK=/path/to/MacOSX.sdk`)
- **App identity:** Bundle identifier `app.dhikr.mac`, `LSUIElement = true` (menu-bar accessory app with no Dock icon)

## Install

Install directly to `~/Applications/Dhikr.app` and launch:

```zsh
zsh scripts/install.sh
```

Pass `--rebuild` to force a fresh release build before installing:

```zsh
zsh scripts/install.sh --rebuild
```

`scripts/install.sh` builds `build/Dhikr.app` (release) if missing, quits any running `Dhikr` instance, copies the bundle to `~/Applications/Dhikr.app`, and opens it. Alternatively, drag `build/Dhikr.app` into `/Applications` (recommended if you enable **Launch at Login**).

> **First launch (ad-hoc signed build):** Because the app is ad-hoc signed and not notarized, macOS Gatekeeper may block the first launch. Right-click `Dhikr.app` → **Open**, or allow it under **System Settings → Privacy & Security → Open Anyway**.

## Build

All build scripts work without Xcode using `swiftc` against the Command Line Tools SDK (default `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`, override via `DHIKR_SDK`):

```zsh
# Release build (default) -> build/Dhikr.app (ad-hoc codesigned)
scripts/build-app.sh release

# Debug build (enables DEBUG flags & demo mode)
scripts/build-app.sh debug

# Fast UI + core type-check (no linking)
scripts/typecheck-ui.sh

# Regenerate vector AppIcon.iconset from scripts/IconRenderer.swift
scripts/make-icon.sh

# Render registered SwiftUI views to build/snapshots/*.png (ar/en × light/dark)
scripts/snapshot.sh
scripts/snapshot.sh MenuBar   # optional name filter
```

## Test

Run the full unit test suite (currently **71 tests**):

```zsh
scripts/run-tests.sh
```

`scripts/run-tests.sh` compiles `DhikrCore` and `DhikrCoreTests` with an XCTest stand-in shim (`scripts/xctest-shim/XCTestShim.swift`) and outputs `Ran N tests, 0 failures`. To run only the pure domain tests:

```zsh
scripts/run-domain-tests.sh
```

All files in `DhikrCoreTests/` are standard XCTest sources and can be moved into an Xcode test target (`xcodebuild test`) unchanged once Xcode is installed.

## Run & Demo

Launch the built release app directly:

```zsh
open build/Dhikr.app
```

### Accelerated Demo Mode (Debug builds only)

For fast end-to-end testing of reminders, snoozes, expiry, and session completion without waiting real minutes, build a debug binary and launch it with `DHIKR_DEMO_SPEED`:

```zsh
scripts/build-app.sh debug
DHIKR_DEMO_SPEED=60 build/Dhikr.app/Contents/MacOS/Dhikr
```

In demo mode:
- The clock runs at `DHIKR_DEMO_SPEED`× wall-clock speed (e.g., `60` = 1 simulated minute per real second).
- Persistence uses an isolated `~/Library/Application Support/Dhikr/store-demo.json` file (and separate heartbeat keys) so your production `store.json` history is untouched.

You can also trigger a **Test Notification** from Settings; test notifications are clearly labeled as tests and never credit a session or history.

## Project Structure

```text
.
├── DHIKR_SPEC.md                        # Product specification (functional source of truth)
├── DHIKR_Design.pdf                     # Visual design reference
├── IMPLEMENTATION_PLAN.md               # Architecture, environment notes, and milestones
├── CLAUDE_CODE_START.md                 # Engineering kickoff prompt
├── docs/
│   ├── CONTRACT.md                      # Module ownership, engine semantics, and coordinator API
│   └── QA_CHECKLIST.md                  # Manual macOS verification checklist
├── scripts/
│   ├── build-app.sh                     # Compiles DhikrCore + Dhikr into ad-hoc signed build/Dhikr.app
│   ├── install.sh                       # Installs build/Dhikr.app to ~/Applications and launches it
│   ├── run-tests.sh                     # Runs all DhikrCoreTests via XCTest shim
│   ├── run-domain-tests.sh              # Runs Domain*Tests via XCTest shim
│   ├── typecheck-ui.sh                  # Fast swiftc -typecheck across DhikrCore + Dhikr
│   ├── snapshot.sh                      # Renders SwiftUI snapshots (ar/en × light/dark) to build/snapshots
│   ├── make-icon.sh                     # Generates Dhikr/Resources/AppIcon.iconset via IconRenderer.swift
│   ├── IconRenderer.swift               # Vector app icon renderer (no bitmap source assets)
│   ├── snapshot/SnapshotMain.swift      # Snapshot runner entry point
│   └── xctest-shim/XCTestShim.swift     # Minimal XCTest stand-in for Command Line Tools builds
├── DhikrCore/                           # Foundation-only core (compiled into the app)
│   ├── Domain/
│   │   ├── Models.swift                 # Value types, enums, EngineState, EngineEffect
│   │   ├── PlanMath.swift               # Plan validation, seed phrases, schedule preview math
│   │   ├── Scheduler.swift              # Deterministic Single / Grouped / Smart Mix batch selection
│   │   └── SessionEngine.swift          # Pure deterministic session state machine
│   ├── Coordinator/
│   │   ├── Protocols.swift              # Clock, NotificationScheduling, WakeScheduling, DhikrRepository
│   │   ├── SessionCoordinator.swift     # @MainActor coordinator: persist-before-effects, reconciliation
│   │   ├── QuietHours.swift             # Midnight-wrapping quiet hours window and boundary math
│   │   ├── RoutineEvaluator.swift       # Calendar/DST-safe daily routine evaluation
│   │   └── HistoryStats.swift           # Today / 7-day / lifetime event ledger aggregation
│   └── Persistence/
│       └── JSONFileRepository.swift     # Atomic JSON store, corruption quarantine, InMemoryRepository
├── DhikrCoreTests/                      # Standard XCTest suite (71 tests across 6 files)
│   ├── DomainPlanMathTests.swift        # Validation, seed examples, preview math
│   ├── DomainSchedulerTests.swift       # Single, Grouped, Smart Mix ordering & rotation
│   ├── DomainEngineTests.swift          # State machine transitions, grace, expiry, idempotency
│   ├── CoordinatorTests.swift           # Persist-before-effects, sleep/wake, quiet hours, recovery
│   ├── PersistenceTests.swift           # Atomic writes, schema version, corruption quarantine
│   └── HelpersTests.swift               # Quiet hours, routine uniqueness, history stats & timezones
└── Dhikr/                               # Native macOS app (SwiftUI + AppKit, LSUIElement)
    ├── App/                             # DhikrApp, AppDelegate, AppEnvironment, WindowManager, SnapshotIndex
    ├── DesignSystem/                    # Theme tokens, adaptive colors, components, template MenuBarIcon
    ├── Services/                        # NotificationService, LoginItemService, ActivityMonitor, WakeTimer,
    │                                    # SettingsStore, L10n, Formatters, DemoClock
    ├── Features/
    │   ├── Onboarding/                  # First-launch setup flow
    │   ├── MenuBar/                     # MenuBarExtra popover dashboard & pending reminder card
    │   ├── PlanEditor/                  # Phrase targets, duration, batch mode, live schedule preview
    │   ├── ManualCounter/               # In-session and standalone manual recitation logging
    │   ├── History/                     # Today / 7-day / lifetime stats, chart, and session log
    │   ├── Presets/                     # Built-in and custom personal plan presets
    │   ├── Settings/                    # Language, appearance, notifications, quiet hours, routine, reset
    │   └── MainWindow/                  # AppKit-hosted tabbed window (Plan, History, Presets, Settings)
    └── Resources/
        ├── Info.plist                   # LSUIElement, bundle metadata, ar/en localizations
        ├── AppIcon.iconset/             # Generated vector iconset
        └── {ar,en}.lproj/               # Feature-scoped .strings tables (Common, Onboarding, Popover,
                                         # Plan, Presets, History, Settings)
```

## Architecture & Decisions

- **Pure `SessionEngine` state machine:** All scheduling, budget accounting, batch selection, and action validation live in pure, Foundation-only Swift (`DhikrCore/Domain`). Mutating actions return `[EngineEffect]` (`scheduleNotification`, `cancelNotification`) rather than performing I/O.
- **Persist-before-effects coordinator:** `SessionCoordinator` copies state, runs the engine transition, and persists atomically via `DhikrRepository` *before* publishing state or scheduling/canceling OS notifications. If persistence fails, in-memory state is unchanged and no side effects execute.
- **Single live logical reminder:** At most one live reminder exists per session (no notification queue storm). Each logical batch has a stable `UUID` and an incrementing `generation`; the OS notification identifier is `uuid#generation`. Reissues and snoozes bump the generation and cancel the previous request ID. Duplicate or stale Done/Snooze callbacks are harmless no-ops.
- **Active-time duration budget:** Session duration tracks *active* elapsed time via `remainingActiveSeconds` and a `lastActiveAt` wall-clock anchor rather than an in-memory countdown timer. Clock rollbacks clamp elapsed time to `0`.
- **Cadence floors & final grace:** The normal minimum interval between reminders is `120 s` (also the minimum pending window). If the user explicitly accepts a frequent plan (`allowFrequent`), the floor lowers to `15 s`. When the active budget expires while a final batch is pending, a `5 min` (`300 s`) final grace window allows confirming it before the session finishes as `timeExpired`.
- **Crash/quit recovery (`launchRecovery`):** On graceful quit (`prepareForQuit`) or unexpected termination, relaunching restores any active session in `.paused` state with `.launchRecovery`, anchored at `min(now, lastHeartbeat ?? now)`. Orphan OS notifications are purged on launch via `reconcile(liveRequestIds:)`. The user resumes explicitly.
- **Composable pause reasons:** Pause reasons are stored as a `Set<PauseReason>` (`manual`, `sleep`, `inactive`, `quietHours`, `permissionDenied`, `launchRecovery`). System sleep, screens asleep, and session resignation are observed via documented `NSWorkspace` notifications when auto-pause is enabled. Exiting quiet hours or waking from sleep never overrides an explicit manual pause.
- **Native notifications only:** The app uses `UNUserNotificationCenter` exclusively. The optional custom floating reminder panel from the spec is intentionally not shipped in v1 because macOS provides no general public API to observe system Focus state; native delivery is the safe default that respects Focus.
- **JSON persistence (documented deviation from SwiftData):** `JSONFileRepository` writes `StoreFile` (`schemaVersion: 1`) atomically to `~/Library/Application Support/Dhikr/store.json`. Corrupt JSON files are quarantined to `store.corrupt-<timestamp>.json` before re-seeding; unreadable files or unsupported future schema versions fail with an error and are **never** overwritten. SwiftData was specified in `DHIKR_SPEC.md`, but its `@Model` macro plugin ships only with Xcode; isolating storage behind `DhikrRepository` allows adding a `SwiftDataRepository` later without changing domain or UI code.
- **Menu-bar UI & windowing:** Uses SwiftUI `MenuBarExtra(.window)` for the popover and an AppKit `WindowManager` (`NSWindow` + `NSHostingController`) for Onboarding and Main windows so window activation works reliably from an `LSUIElement` accessory app.

## Data Model

Defined in `DhikrCore/Domain/Models.swift` (Foundation `Codable`, `Sendable` value types):

| Type | Kind | Key fields / cases |
|---|---|---|
| `Phrase` | struct | `id`, `textAr`, `textEn?`, `isCustom`, `sortOrder`, `createdAt` |
| `PlanEntry` | struct | `phraseId?`, `phraseSnapshot`, `target` (`0` = excluded) |
| `Plan` | struct | `entries`, `durationSeconds`, `batchSize`, `mode` (`effectiveBatchSize` = `1` in `.single`) |
| `Preset` | struct | `id`, `name`, `plan`, `sortOrder` (seeded: `morning`, `work`, `evening`) |
| `SessionTarget` | struct | `id`, `phraseId?`, `phraseSnapshot`, `targetCount`, `sortOrder` |
| `Session` | struct | `id`, `presetId?`, `startedAt`, `endedAt?`, `state`, `totalDurationSeconds`, `remainingActiveSeconds`, `lastActiveAt?`, `pauseReasons`, `rotationCursor`, `planRevision`, `timezoneId`, `mode`, `batchSize`, `allowFrequent`, `targets` |
| `Reminder` | struct | `id`, `sessionId`, `targetId`, `phraseSnapshot`, `count`, `dueAt`, `expiresAt?`, `state`, `generation`, `notificationRequestId` (`uuid#generation`), `snoozedUntil?`, `handledAt?`, `plannedInterval` |
| `CompletionEvent` | struct | `id`, `sessionId?`, `targetId?`, `phraseId?`, `phraseSnapshot`, `count`, `source`, `reminderId?`, `generation?`, `createdAt`, `timezoneId`, `reversalOf?` |
| `Routine` | struct | `id`, `presetId`, `localStartMinutes`, `enabled`, `lastRunLocalDateKey?` (`yyyy-MM-dd`) |
| `EngineState` | struct | `session`, `reminder?`, `events` (persisted atomically per session; confirmed counts derive from `events`) |
| `EngineEffect` | enum | `.scheduleNotification(Reminder)`, `.cancelNotification(requestId: String)` |
| `ReminderMode` | enum | `.single`, `.grouped`, `.smartMix` |
| `SessionState` | enum | `.active`, `.paused`, `.completed`, `.ended`, `.timeExpired` |
| `PauseReason` | enum | `.manual`, `.sleep`, `.inactive`, `.quietHours`, `.permissionDenied`, `.launchRecovery` |
| `ReminderState` | enum | `.scheduled`, `.pending`, `.confirmed`, `.snoozed`, `.skipped`, `.expired`, `.canceled` |
| `EventSource` | enum | `.notification`, `.manual` |

## Localization

- **Languages:** Arabic (`ar`, default, RTL) and English (`en`, LTR).
- **Tables:** Feature-scoped `.strings` files under `Dhikr/Resources/ar.lproj/` and `Dhikr/Resources/en.lproj/`: `Common`, `Onboarding`, `Popover`, `Plan`, `Presets`, `History`, `Settings`.
- **Runtime switching:** `L10n.t(_:_:_:)` resolves strings directly from the selected `<lang>.lproj` bundle at runtime without requiring an app relaunch, while `SettingsStore` updates `.environment(\.layoutDirection, ...)` and `.environment(\.locale, ...)` on every scene and window.
- **Formatting:** `Formatters.swift` handles localized durations, intervals, countdowns, and Arabic plural forms (`مرة واحدة` / `مرتين` / `مرات` / `مرة`). Counters use `.monospacedDigit()` tabular numerals.

## Accessibility

- **Appearance & contrast:** Native macOS light, dark, and system modes using semantic text colors (`Color.primary`, `Color.secondary`) and adaptive surfaces. `DS.border(for:)` and `DS.dividerColor(for:)` strengthen borders and dividers when **Increase Contrast** is enabled.
- **Motion:** Respects macOS **Reduce Motion** preferences; restrained visual transitions without decorative animation loops.
- **VoiceOver & typography:** Native system typography with Arabic diacritic shaping, scalable layouts, accessible menu-bar descriptions (including paused and permission-denied states), and text-accessible chart values.
- **Keyboard:** Configurable local Done shortcut (`doneShortcutEnabled`) for confirming a pending reminder without requiring global accessibility permissions.

## Limitations

- **Ad-hoc signed, not notarized:** First launch may require right-click → **Open** or **System Settings → Privacy & Security → Open Anyway**. **Launch at Login** (`SMAppService.mainApp`) may require approval in **System Settings → General → Login Items** and works most reliably when installed in `/Applications` or `~/Applications`.
- **Notification action buttons:** macOS displays the **Done** and **Snooze** buttons only when a notification banner is expanded (or when the app's notification style is set to **Alerts** in System Settings). The pending reminder is always reachable from the menu-bar popover.
- **Notification tap behavior:** Clicking a delivered notification opens the popover/pending reminder on a best-effort basis; it never marks a reminder done automatically.
- **Focus / Do Not Disturb:** System Focus may suppress or delay notification delivery. Because macOS has no public API to observe arbitrary Focus states, the active session timer does not pause for Focus; any missed reminders remain in the remaining count and are redistributed without catch-up bursts.
- **Numerals:** English locale (and Arabic counters) render Western digits (`0–9`) for consistency and legibility.
- **Persistence:** Uses `JSONFileRepository` rather than SwiftData (SwiftData's macro plugin requires Xcode).
- **No Xcode project yet:** Built and tested via Command Line Tools scripts (`scripts/build-app.sh`, `scripts/run-tests.sh`).
- **Manual GUI verification:** UI flows, native notifications, sleep/wake, Focus, and Launch at Login are not covered by automated GUI tests — see [docs/QA_CHECKLIST.md](docs/QA_CHECKLIST.md).

## Next Steps

1. **Xcode project & `xcodebuild`:** Create an `.xcodeproj` wrapping `DhikrCore`, `Dhikr`, and `DhikrCoreTests` once Xcode is installed, and run the existing XCTest suite via `xcodebuild test`.
2. **SwiftData repository:** Implement `SwiftDataRepository` conforming to `DhikrRepository` with an automatic one-time import from `store.json`.
3. **Signing & notarization:** Sign with a Developer ID Application certificate and notarize via `notarytool` so Gatekeeper opens cleanly on any Mac.
4. **Intel QA:** the universal binary includes an `x86_64` slice, but it has not been run on an Intel Mac yet.
