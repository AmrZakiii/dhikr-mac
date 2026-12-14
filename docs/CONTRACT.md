# Dhikr — implementation contract (read before writing any code)

Functional source of truth: `DHIKR_SPEC.md` (§5 scheduling, §7 data, §8 tests). Visual: `DHIKR_Design.pdf`.
This file fixes the module layout, APIs and exact semantics so parallel workers stay consistent.

## Layout and file ownership

```
scripts/build-app.sh          lead only (swiftc build + .app bundle; no Xcode available)
DhikrCore/                    Foundation ONLY (no SwiftUI/AppKit/UserNotifications/SwiftData) — compiled with the app
  Domain/Models.swift         lead only (contract types)
  Domain/PlanMath.swift       worker H1
  Domain/Scheduler.swift      worker H1  (pure batch selection)
  Domain/SessionEngine.swift  worker H1  (pure state machine)
  Persistence/JSONFileRepository.swift   worker H2 (Codable snapshot, atomic writes)
  Coordinator/…               worker H2
DhikrCoreTests/               XCTest sources (run via scripts/run-tests.sh shim; later xcodebuild)
  Domain*Tests.swift          worker H1
  Coordinator*/Persistence*   worker H2
Dhikr/                        app target (SwiftUI + AppKit), LSUIElement
  App/ Services/              worker H2
  DesignSystem/ Features/…    UI workers
  Resources/                  lead / UI workers
```
Never edit a file you do not own. Never add third-party dependencies. All public DhikrCore API is `public`.

## Constants (EngineConfig defaults)
- `minInterval = 120` s (normal floor between reminders, also the min pending window)
- `frequentFloor = 15` s (floor when `session.allowFrequent`)
- `finalGrace = 300` s
- Plan validation: duration 300…86_400 s; batch ≥ 1; every target ≥ 0; at least one target > 0; trimmed phrase non-empty.

## Definitions
- `confirmed(t)` = sum of `count` over `state.events` with `targetId == t.id` (reversals negative; none in v1).
- `R(t) = max(0, t.targetCount - confirmed(t))`. B = `session.effectiveBatchSize`.
- `remainingBatches = Σ ceil(R(t)/B)` over targets with R > 0.
- Active budget: when `state == .active`, `elapsed = max(0, now - lastActiveAt)` (clock rollback ⇒ 0),
  `remainingActive(now) = max(0, remainingActiveSeconds - elapsed)`, `deadline = lastActiveAt + remainingActiveSeconds`.
  When paused, `remainingActive = remainingActiveSeconds` (frozen). Whenever the engine re-anchors (pause, resume, edit,
  extend) it sets `remainingActiveSeconds = remainingActive(now)` and `lastActiveAt = now` (or nil when pausing).

## Batch selection (Scheduler, pure)
- `.grouped`: first target in `targets` order with R > 0; count = min(B, R).
- `.smartMix` and `.single`: round-robin. Start at index `rotationCursor % n`, scan cyclically, pick first with R > 0;
  count = min(B, R). After a confirm, skip or expiry of a reminder for target at index i: `rotationCursor = (i + 1) % n`.
  Snooze does NOT rotate. Deterministic, no randomness, no starvation.

## Scheduling the next reminder (`scheduleNext`)
Called only when session is active, no live reminder exists and remainingBatches > 0:
- `interval = remainingActive(now) / remainingBatches`; `floor = allowFrequent ? frequentFloor : minInterval`;
  `dueAt = now + max(interval, floor)`.
- New Reminder: new UUID, generation 0, state `.scheduled`, `plannedInterval = max(interval, floor)`.
- Effect `.scheduleNotification(reminder)`.
- Initial due on start is therefore `start + duration/N` (600/8h/B10 ⇒ 480 s).

## advance(now) — idempotent; call on every wake, launch, and after any action
Loop until stable:
1. If session not active: return.
2. Live reminder `.scheduled` and `now >= dueAt` ⇒ `.pending`, `expiresAt = pendingExpiry(dueAt)`.
   Live reminder `.snoozed` and `now >= snoozedUntil` ⇒ `.pending`, `expiresAt = pendingExpiry(snoozedUntil)`.
   `pendingExpiry(t)`: `w = max(minInterval, plannedInterval)`; if `t + w <= deadline` ⇒ `t + w`,
   else ⇒ `min(t + w, max(t, deadline) + finalGrace)`.
   (No notification effect here — the OS already delivered it at dueAt.)
3. `.pending` and `now >= expiresAt` ⇒ `.expired` (handledAt = now), effect cancelNotification, rotate cursor.
4. Budget: if `now >= deadline` (remainingActive == 0):
   - if a live `.pending` reminder with `expiresAt > now` exists ⇒ wait (grace).
   - else: any live reminder ⇒ `.expired` + cancel effect; session ⇒ `.timeExpired` (unless all targets met ⇒ `.completed`),
     `endedAt = now`, re-anchor budget to 0.
5. If no live reminder and remainingBatches > 0 and budget > 0 ⇒ scheduleNext.
6. If remainingBatches == 0 ⇒ `.completed`, endedAt = now, cancel any live reminder.
`nextWakeDate(state)`: earliest of live reminder dueAt / snoozedUntil / expiresAt, and deadline (active only). nil otherwise.
NEVER produce more than one live reminder. A skipped/missed batch stays in R and is redistributed; never a catch-up burst.

## Actions (all return `[EngineEffect]`; all are no-ops — returning [] and not mutating — when invalid/stale)
- `start(plan, presetId, now, timeZone, allowFrequent) throws -> (EngineState, [EngineEffect])`
  validates (PlanError), drops zero-target entries, creates targets in order, state active, lastActiveAt = now,
  remainingActiveSeconds = duration, then scheduleNext. Throws `.intervalTooShort` if initial interval < 120 s and
  !allowFrequent; with allowFrequent, still throws `.intervalTooShort` if interval < 15 s.
- `confirm(reminderId, generation, now)`: valid iff session active, live reminder id matches, generation matches,
  state ∈ {pending, snoozed}. Credit `min(count, R(target))` (if 0, still consume). Append CompletionEvent
  (source .notification, reminderId, generation, timezoneId = session.timezoneId). Duplicate guard: if any event already
  has this reminderId ⇒ no-op. Reminder ⇒ `.confirmed`, handledAt; effect cancel; rotate; then advance(now).
- `snooze(reminderId, generation, minutes, now)`: valid iff active, matches, state ∈ {pending, snoozed}.
  generation += 1, new requestId, state `.snoozed`, snoozedUntil = dueAt = now + minutes*60, expiresAt = nil.
  Effects: cancel old requestId, schedule new. No rotation, no credit.
- `skip(reminderId, generation, now)`: valid iff active, matches, live. ⇒ `.skipped`, cancel, rotate, advance.
- `logManual(targetId, count, now) -> (credited: Int, effects)`: count ≥ 1; session active or paused; credited =
  min(count, R). Event source .manual, no reminderId. If a live reminder is for this target: if new R == 0 ⇒ reminder
  `.canceled` + cancel effect (no rotation… then advance schedules the next phrase); else if R < reminder.count ⇒
  reissue: generation += 1, count = min(B, R), same dueAt/state, effects cancel old + schedule new
  (if state is pending, schedule with dueAt = now so it re-presents). If all targets met ⇒ completed.
- `pause(reason, now)`: insert reason. If session was active: re-anchor (remainingActiveSeconds = remainingActive(now),
  lastActiveAt = nil), state `.paused`, live reminder ⇒ `.canceled` + cancel effect. If already paused: only insert.
  Finished sessions: no-op.
- `resume(reasons: Set<PauseReason>, now)`: remove those reasons. If set becomes empty and state paused: state active,
  lastActiveAt = now, then advance(now) (schedules next = now + interval ⇒ no instant burst). If remainingActive == 0 ⇒
  timeExpired.
- `end(now)`: active/paused ⇒ `.ended`, endedAt, cancel live reminder.
- `extend(by seconds, now)`: for active, paused or timeExpired with remainingBatches > 0. totalDurationSeconds += s,
  remainingActiveSeconds += s (re-anchor first if active). timeExpired ⇒ active, endedAt = nil, lastActiveAt = now. advance.
- `editPlan(edits: [TargetEdit], durationSeconds?, batchSize?, mode?, now) throws`: TargetEdit { targetId: UUID?
  (nil = new), phraseId, phraseSnapshot, targetCount }. Order of edits = new order. Throws `.targetBelowConfirmed(targetId)`
  if targetCount < confirmed for a kept target; `.noPositiveTarget` unless at least one edit has targetCount > 0. Existing targets not present in edits: if confirmed > 0 keep
  (appended at end) with targetCount = confirmed; else drop. Phrase snapshot of existing targets is never changed.
  Duration change: new remainingActiveSeconds = max(0, newDuration - (oldTotal - remainingActive(now))).
  planRevision += 1; cancel live reminder (state `.canceled`); rotationCursor = 0; advance.
- Static `manualEventOutsideSession(phrase:count:now:timeZone:) -> CompletionEvent` (sessionId nil).

## Derived read helpers (on SessionEngine or extensions, public)
`confirmed(for:in:)`, `remaining(for:in:)`, `totalTarget`, `totalCompleted`, `remainingBatches`, `remainingActive(now)`,
`projectedEnd(now)` (= now + remainingActive when active), `isOnTrack(now)` (remainingActive >= remainingBatches * floor).

## PlanMath.preview(plan, allowFrequent) -> PlanPreview
`{ total, batchCount, interval, warnings: [.frequent(interval)] , errors: [PlanError] }`. Examples (tests MUST cover):
600 seed targets / 480 min / B10 ⇒ 60 batches, 480 s. 120 (4×30) / 6 h / B5 ⇒ 24, 900 s. [12,7] B5 ⇒ 5 batches
with counts 5,5,2 then 5,2 in grouped order, total 19.

## PlanError
`noPositiveTarget, negativeTarget, invalidDuration, invalidBatchSize, emptyPhrase, intervalTooShort, targetBelowConfirmed(UUID)`.

---------------------------------------------------------------------------------------------------
## Coordinator layer (DhikrCore/Coordinator, Foundation only, synchronous, @MainActor)

All protocols synchronous so the coordinator is trivially testable with fakes; real adapters hop to async internally.

```swift
public protocol Clock { func now() -> Date }                       // SystemClock: Date()
public protocol NotificationScheduling: AnyObject {
    func schedule(_ reminder: Reminder, silent: Bool)               // fire at reminder.dueAt (immediately if past)
    func cancel(requestIds: [String])                               // remove pending AND delivered
}
public protocol WakeScheduling: AnyObject { func scheduleWake(at date: Date?) } // nil = cancel; app calls coordinator.handleWake()
public protocol DhikrRepository: AnyObject {
    func loadCurrentState() throws -> EngineState?                  // most recently started session (any state)
    func save(_ state: EngineState) throws                          // atomic upsert of session+targets+reminder+events
    func appendStandaloneEvent(_ event: CompletionEvent) throws     // manual entry outside a session
    func allEvents() throws -> [CompletionEvent]                    // for stats (small data; fine for v1)
    func sessionHistory(limit: Int) throws -> [EngineState]         // newest first
    func loadPhrases() throws -> [Phrase];  func savePhrases(_ p: [Phrase]) throws
    func loadPresets() throws -> [Preset];  func savePreset(_ p: Preset) throws;  func deletePreset(id: UUID) throws
    func loadRoutine() throws -> Routine?;  func saveRoutine(_ r: Routine?) throws
    func deleteAllData() throws                                     // history + sessions (keeps phrases/presets)
}
public struct CoordinatorSettings { var silent: Bool; var snoozeMinutes: Int; var autoPause: Bool;
                                    var quietHours: QuietHours? }   // provided via closure, read at use time
```

`@MainActor public final class SessionCoordinator: ObservableObject`
- `@Published private(set) var state: EngineState?`, `@Published private(set) var lastError: CoordinatorError?`
- `init(engine:repository:notifier:wake:clock:settings: @escaping () -> CoordinatorSettings, heartbeatStore: HeartbeatStore)`
  (`HeartbeatStore` protocol: `var lastHeartbeat: Date? {get set}`, `var cleanShutdown: Bool {get set}`).
- Every mutating action: copy state → engine action → `try repository.save(copy)`; on throw: keep old state,
  set lastError, apply NO effects, return false. On success: publish, apply effects (schedule uses settings().silent),
  heartbeat = now, reschedule wake at `min(engine.nextWakeDate, now + 60)` while active (heartbeat cadence), nil otherwise.
- `launch()`: load state. If session active ⇒ `pause(.launchRecovery)` anchored at `min(now, lastHeartbeat ?? now)`
  (crash or quit — user must Resume; never assume they were active). Cancel every notification request id except
  none (session is now paused) — app adapter additionally purges orphans (`reconcile(liveRequestIds:)` cancels any
  id not equal to the live reminder's requestId). Then apply quiet hours and advance.
- `start(plan:presetId:allowFrequent:) throws` (refuses if a non-finished session exists ⇒ `.sessionAlreadyActive`).
- `confirm(requestId:)`, `snooze(requestId:minutes:)` (minutes nil ⇒ settings().snoozeMinutes),
  `confirmCurrent()`, `snoozeCurrent()`, `skipCurrent()` — parse requestId with `Reminder.parse`.
- `logManual(targetId:count:) -> Int` (credited), `logStandalone(phrase:count:)` (no session or finished session).
- `pauseByUser()` ⇒ pause(.manual). `resumeByUser(notificationsAuthorized: Bool)` removes
  [.manual, .launchRecovery] plus .permissionDenied if authorized. System hooks: `systemWillSleep()`, `systemDidWake()`,
  `sessionResignedActive()`, `sessionBecameActive()` (only when settings().autoPause), `notificationAuthorizationChanged(_:)`
  (false ⇒ pause(.permissionDenied); true never auto-resumes).
- `end()`, `extend(bySeconds:)`, `editPlan(...)` (forwards to engine), `handleWake()` (advance + quiet hours + heartbeat),
  `prepareForQuit()` (pause(.launchRecovery) at now, cleanShutdown = true, cancel live notification).
- `nextReminderDate`, `isOnTrack` convenience getters.

### Pure helpers (DhikrCore/Coordinator)
- `public struct QuietHours: Codable, Equatable { startMinutes: Int; endMinutes: Int }` with
  `contains(_ date:, calendar:) -> Bool` (wraps midnight when start > end; start == end ⇒ never) and
  `nextBoundary(after:calendar:) -> Date`. Coordinator: inside ⇒ pause(.quietHours), outside ⇒ resume([.quietHours]);
  wake also scheduled at next boundary.
- `public enum RoutineDecision: Equatable { case none, startNow(dateKey: String), offer(dateKey: String) }`;
  `RoutineEvaluator.evaluate(routine:, now:, calendar:, hasUnfinishedSession: Bool, startWindow: TimeInterval = 120)`:
  disabled or already ran today (lastRunLocalDateKey == today key) or before today's start ⇒ none; unfinished session
  exists ⇒ offer(…) only as a non-intrusive notice (never replace); within startWindow after start ⇒ startNow; later
  same day ⇒ offer. Date key "yyyy-MM-dd" in `calendar` (its timeZone). DST-safe via Calendar, never 24h arithmetic.
- `public struct HistoryStats` built by `HistoryStats.compute(events:, now:, calendar:)`: `today`, `last7: [(day: Date, total: Int)]`
  oldest→today (zeros included), `week` (sum of last7), `lifetime`. Day of an event = its createdAt in the calendar
  of its own `timezoneId` (fallback calendar.timeZone). Counts only events (reversals subtract).

---------------------------------------------------------------------------------------------------
## App layer (Dhikr/, SwiftUI + AppKit). Single module "Dhikr" (DhikrCore sources compiled in).

### Ownership
- H3 (hydrogen): `Dhikr/App/*`, `Dhikr/Services/*`, `Dhikr/Resources/{ar,en}.lproj/Common.strings`.
- N1 (neon):     `Dhikr/Features/MenuBar/*`, `Features/ManualCounter/*`, `Features/PlanEditor/*`, `Features/Onboarding/*`,
                 `Resources/{ar,en}.lproj/Popover.strings`, `Plan.strings`, `Onboarding.strings`.
- N2 (neon):     `Dhikr/Features/History/*`, `Features/Presets/*`, `Features/Settings/*`, `Features/MainWindow/*`,
                 `Resources/{ar,en}.lproj/History.strings`, `Presets.strings`, `Settings.strings`.
- N0 (neon):     `Dhikr/DesignSystem/*` (done first; others only USE it).
Stub files under Features/ created by the lead are OWNED by the worker of that folder (replace them freely).

### Root views (names fixed; H3 references them, N1/N2 implement)
- `struct PopoverRootView: View` (N1) — content of MenuBarExtra(.window), width 360, adaptive height (ScrollView if needed).
- `struct OnboardingView: View` (N1) — shown in window id "onboarding" on first launch.
- `struct MainWindowView: View` (N2) — window id "main": sidebar/segmented tabs Plan | History | Presets | Settings,
  selected via `env.mainTab` (`enum MainTab: String { plan, history, presets, settings }`, defined by H3).
  The Plan tab hosts N1's `struct PlanEditorView: View`.

### Environment (H3) — injected with `.environmentObject(env)` into every scene
`@MainActor final class AppEnvironment: ObservableObject` with:
- `let coordinator: SessionCoordinator`, `let repository: DhikrRepository`, `let settings: SettingsStore`,
  `let notifications: NotificationService`, `let loginItem: LoginItemService`
- `@Published var mainTab: MainTab`, `@Published var phrases: [Phrase]`, `@Published var presets: [Preset]`,
  `@Published var routine: Routine?`, `@Published var routineOffer: RoutineDecision` (.none when nothing to show)
- `func openMain(_ tab: MainTab)`, `func openOnboarding()`, `func quit()` (coordinator.prepareForQuit then NSApp.terminate)
- `func savePhrases(_:)`, `func addCustomPhrase(textAr: String, textEn: String?) throws -> Phrase` (trim, reject blank),
  `func deletePhrase(id:)` (custom only), `func savePreset(_:)`, `func deletePreset(id:)`, `func duplicatePreset(id:)`,
  `func saveRoutine(_:)`, `func defaultPlan() -> Plan` (last used plan from settings, else seed targets / 8h / B10 / smartMix),
  `func rememberLastPlan(_:)`, `func resetAllData() throws` (history + sessions; caller must confirm first)
- `func displayName(ofPreset: Preset) -> String` (localizes "morning"/"work"/"evening" keys, else raw name)

`final class SettingsStore: ObservableObject` (UserDefaults, `@Published` properties, persisted on set):
`language: AppLanguage (.ar/.en, default .ar)`, `appearance: AppAppearance (.system/.light/.dark)`,
`displayMode: MenuBarDisplay (.iconOnly/.progress/.countdown)`, `silent: Bool (false)`, `snoozeMinutes: Int (5; 5/15/30)`,
`autoPause: Bool (true)`, `quietHoursEnabled: Bool (false)`, `quietStartMinutes: Int (22*60)`, `quietEndMinutes: Int (6*60)`,
`onboardingComplete: Bool`, `doneShortcutEnabled: Bool (true)`, `lastPlan: Plan?`.
`var layoutDirection: LayoutDirection` (.rightToLeft for ar), `var locale: Locale`, `var colorScheme: ColorScheme?`.

`NotificationService` (ObservableObject): `@Published var authorization: NotificationAuth (.notDetermined/.denied/.authorized/.provisional)`,
`func requestAuthorization() async -> Bool`, `func refreshAuthorization()`, `func openSystemSettings()`,
`func sendTestNotification()` (DEBUG + Settings "Test": content clearly marked test, category without Done credit — test never
touches the coordinator). Implements `NotificationScheduling`. Category "DHIKR_REMINDER" with actions DONE ("تم الذكر"/"Done",
foreground false) and SNOOZE ("بعد N دقائق"/"In N min"). Delegate: DONE ⇒ coordinator.confirm(requestId:), SNOOZE ⇒ snooze,
default tap ⇒ open popover/pending card (do NOT confirm), dismiss ⇒ nothing. willPresent ⇒ [.banner, .list, (.sound unless silent)].
`LoginItemService` (ObservableObject): `@Published var status: LoginItemStatus (.enabled/.disabled/.requiresApproval/.unavailable)`,
`func setEnabled(_:)`, `func openLoginItemsSettings()`.

### Localization
`enum L10n { static func t(_ key: String, _ table: String = "Common", _ args: CVarArg...) -> String }` (H3) resolves against
the bundle's `<lang>.lproj/<table>.strings` for `settings.language` (runtime switch, no relaunch); missing key ⇒ returns key.
Views call e.g. `Text(L10n.t("popover.start", "Popover"))`. Every visible string goes through L10n — Arabic AND English
provided for every key. Numbers: use `Text("\(n)")` / `.monospacedDigit()` with the environment locale (Arabic UI may show
Western digits — keep Western digits for clarity/consistency; do not reverse numerals manually).
Root of every scene applies `.environment(\.layoutDirection, settings.layoutDirection)`, `.environment(\.locale, settings.locale)`,
`.preferredColorScheme(settings.colorScheme)`.

### Formatting helpers (H3, Dhikr/Services/Formatters.swift)
`Fmt.duration(_ seconds: TimeInterval) -> String` ("8 h", "1 h 30 min", "45 min" localized),
`Fmt.interval(_ seconds:) -> String` ("8 min", "45 s"), `Fmt.countdown(to: Date, now: Date) -> String` ("07:59"),
`Fmt.time(_ date:) -> String` (short local time), `Fmt.timesPhrase(_ n: Int) -> String` (Arabic "ردّد الذكر 10 مرات" / "Recite 10 times",
with correct Arabic plural forms: 1 مرة واحدة, 2 مرتين, 3–10 مرات, 11+ مرة).

### Additions (lead, round 2)
- Windows are AppKit-managed (reliable from an accessory app): `WindowManager` (H3, `Dhikr/App/WindowManager.swift`) with
  `show(.main)` / `show(.onboarding)` creating/reusing an `NSWindow` hosting SwiftUI (`NSHostingController`), applying the
  same root environment modifiers, activating the app (`NSApp.activate(ignoringOtherApps: true)`). `env.openMain(tab)` and
  `env.openOnboarding()` call it. `DhikrApp` keeps only the `MenuBarExtra` scene (+ an empty `Settings {}` if needed).
- `env.closePopover()` (H3): dismisses the MenuBarExtra window (e.g. `NSApp.keyWindow?.close()` when it is the popover).
- Plan editor API (N1, used by N2 for presets):
  `enum PlanEditorContext: Equatable { case newSession; case editActiveSession; case editPreset(Preset?) }` and
  `PlanEditorView(context: PlanEditorContext = .newSession, onDone: (() -> Void)? = nil)`.
  `.editPreset(nil)` = create new preset; on Save calls `env.savePreset`. `.newSession` offers Start + Save as preset.
  `.editActiveSession` shows a preview/confirmation before calling `coordinator.editPlan`.
- Snapshots: each feature folder may add `<Folder>Snapshots.swift` (unique filename!) inside `#if SNAPSHOT`, defining
  `register<Folder>Snapshots()`; the lead lists them in `Dhikr/App/SnapshotIndex.swift`. Workers tell the lead the function
  names in their final report; MenuBar and MainWindow are pre-registered. Run `./scripts/snapshot.sh <filter>` and LOOK at
  `build/snapshots/*.png` to verify layout in ar/en × light/dark.
