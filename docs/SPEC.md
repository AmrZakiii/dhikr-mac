# ذِكْر — Dhikr for Mac

**Product specification · v1.0 · December 2026**  
Companion visual design: `DHIKR_Design.pdf`. Start an implementation session with `CLAUDE_CODE_START.md`.

## 1. Product intent

A calm, Arabic-first, native macOS menu-bar application that helps a person remember to recite dhikr during normal Mac use. The user selects phrases, sets a personal target for each phrase, and chooses a duration. The app distributes small recitation batches over that duration and delivers a reminder with a one-click confirmation. A confirmation means the user reports having recited the stated count; it is not inferred from time, dismissal, speech, or notification delivery.

**Product promise:** A gentle reminder, one click, back to work. No account, network, cloud, AI, subscription, advertising, competitive points, leaderboard, or moral judgment. Local-first; works offline. Arabic title exactly `ذِكْر`, English `Dhikr`. Personal numerical targets and routine labels are organizational examples, not religious prescriptions. Do not claim that any suggested count is Sunnah. A sourced morning/evening adhkar library is a later, separate feature, not part of v1.

## 2. Scope and priorities

| Priority | Capability |
|---|---|
| P0 | Menu-bar-only app, local persistence, first-run onboarding, editable per-phrase targets, start/pause/resume/end session, balanced scheduler, native notification permission and actions, snooze, confirm exactly once, manual count, session restore, automatic pause on sleep/session inactivity, light/dark/system appearance, Arabic RTL and English LTR, launch at login toggle, accessible settings and quit |
| P1 (complete for v1 after P0) | Saved presets, optional daily routine, statistics/history, display modes, silent notifications, configurable snooze, shortcuts, custom floating reminder as **opt-in experimental** only when it can be implemented safely; use native notifications by default |
| Later | Verified traditional adhkar library with sources, opt-in local export/import improvements, any cross-device sync only if separately requested |

Do not expand to iOS, web, cloud sync, or an Electron/Tauri shell. P0 should be usable before adding P1. Avoid nonfunctional buttons and placeholder persistence.

## 3. Design system

- Icon: forest-green rounded square with an ivory/gold ring of small prayer-bead dots and Arabic `ذِكْر` wordmark. Use a monochrome template bead icon for the menu bar, 16–18 pt, respecting system tint. No brand assets required; create vector assets and validate legibility at actual size.
- Palette: Forest `#193E35`, Soft Gold `#D5CA9F`, Ivory `#F5F3EB`, Dark `#1B1C1E`, dark card `#191F1D`, dark border `#3C4541`, secondary sage `#A8CBB2`, light accent `#50866C`. Use semantic system colors for text, warnings, disabled states, focus rings and adaptive materials; check contrast. Gold is decorative, not tiny body text on ivory.
- Typography: native macOS system type with Arabic fallback. Proper Arabic shaping/diacritics and text direction; never rasterize text. Use Dynamic Type equivalents / accessible scalable layout. Title 22–26 pt, body 13–15 pt, metadata 11–12 pt, reminder phrase 22–28 pt. Tabular digits for counters. RTL in Arabic, LTR in English, including directional controls; don't reverse numeric sequences manually.
- Spacing: 4/8/12/16/24 pt grid. Popover ~340–380 pt wide, adaptive height with scroll if needed. Settings ~620–760 pt wide. Floating card ~340–380 pt wide. Rounded corners 12–20 pt; restrained translucent native material and subtle dividers. Avoid visual noise, strong animation and excessive shadows. Respect Reduce Motion and Increase Contrast.
- Menu-bar options: icon only (default), icon + completed/target, icon + next reminder countdown. Countdown updates no more frequently than necessary; avoid per-frame polling. Status visible when paused or notification permission is missing.
- PDF screens are visual references, not pixel-exact AppKit screenshots. Native notification appearance and button exposure are controlled by macOS; accessibility and native conventions take precedence.

## 4. Screen specifications and flows

### 4.1 First launch
1. Welcome with wordmark and succinct privacy statement; Arabic default, English selectable.
2. Offer launch at login (opt-in, explain system setting); do not enable without user choice.
3. Select existing phrases and personal targets; set duration and batch mode. Show schedule preview and warning if frequent. No reminders until user explicitly starts a session.
4. Explain and request notification permission in context. If denied, show a clear status and open System Settings guidance; allow manual counting and editing. Do not silently bypass denial with a floating panel.
5. Start session; land in menu-bar dashboard. No normal Dock icon or main window at launch. Provide a path to Settings, Help and Quit.

### 4.2 Menu-bar popover (PDF p. 3)
- Header: icon, `ذِكْر`, short tagline; settings button.
- Main progress ring plus completed/total, remaining count, active/paused/completed/ended state. Next reminder countdown and next phrase when available.
- Quick duration and per-reminder count selectors are editable when configuring a new session. During an active session, expose Edit plan with explicit preview/confirmation; preserve already confirmed counts. Do not reset progress silently.
- Next reminder card includes interval and total planned batches. Primary action Start / Pause / Resume depending on state. Secondary: manual count, edit plan, history, settings, quit. Completed state: gentle `الحمد لله، أكملت وردك اليوم` and Start new session. No celebratory fireworks.
- If pending reminder exists, show the exact pending phrase/count and action to confirm or snooze, so native banner dismissal does not make it inaccessible.

### 4.3 Plan editor (PDF p. 4)
Each row: enabled toggle, Arabic phrase, personal target stepper/numeric field, optional edit/remove for custom items. Positive integer targets for enabled rows; zero means excluded. At least one positive target required. Suggested presets (all editable):

| Seed Arabic text | English meaning | Example target |
|---|---|---:|
| سُبْحَانَ اللَّهِ | Glory be to Allah | 100 |
| الْحَمْدُ لِلَّهِ | Praise be to Allah | 100 |
| اللَّهُ أَكْبَرُ | Allah is greatest | 100 |
| لَا إِلَهَ إِلَّا اللَّهُ | There is no deity but Allah | 100 |
| أَسْتَغْفِرُ اللَّهَ | I seek Allah's forgiveness | 100 |
| اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ | O Allah, send blessings upon Muhammad | 50 |
| لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ | There is no power or might except through Allah | 50 |

Also offer optional custom entry `أَشْهَدُ أَنْ لَا إِلَهَ إِلَّا اللَّهُ`. Preserve exact user-entered phrase; trim whitespace, reject blank, allow diacritics and multiword text, wrap long phrases. Don't equate the testimony with the shorter phrase automatically. A transliteration is optional, not a replacement for Arabic.

Duration quick picks 2/4/6/8/12 h, custom duration in minutes/hours (suggest 5 min–24 h, validated). Batch sizes 1/5/10/20/50 plus custom positive integer. Mode: Single (one recitation), Grouped (same phrase repeated; grouped ordered), Smart Mix (balanced rotation between single-phrase batches; default grouped size 10). Preview total, batch count, approximate interval, start/end estimated based on active elapsed time. Show confirmation if interval <2 min; recommend changing batch or duration. Do not silently change user targets. Save as preset, Start session. Edits mid-session preserve counts and phrase snapshots; prevent target below completed count, or require starting a new plan; remove a completed phrase only from future scheduling while retaining history.

### 4.4 Reminders (PDF p. 5)
Native `UNUserNotificationCenter` notification (default). Title `ذِكْر`; body exact phrase and count, e.g. `سُبْحَانَ اللَّهِ` + `ردّد الذكر 10 مرات`. Actions `تم الذكر` (Done), `بعد 5 دقائق` (Snooze default), and optional Skip in popover. Configure notification categories and delegate early; macOS may hide action buttons until interaction/expansion; don't promise custom native banner rendering or persistent delivery. Silent mode means no sound requested; system settings and Focus control delivery. No critical/time-sensitive bypass. On tap, show pending reminder in popover/window rather than marking it done.

- Done: record one completion event with exactly the pending count, cap to remaining, mark reminder consumed, dismiss/remove matching notification, reschedule. Duplicate clicks/delegate delivery are harmless.
- Snooze: same reminder ID/logical batch, do not count, schedule one replacement at user-selected 5/15/30 min. No other reminder while snoozed. Skip/dismiss/timeout never counts. Dismissal callback is best-effort; expired pending reminders can be replaced/rebalanced without claiming progress. If user returns late, pending reminder may be confirmed via popover only while valid.
- Optional custom floating notification: AppKit non-activating panel + SwiftUI, top-right of appropriate screen within visible frame, no focus stealing or fullscreen takeover; keyboard accessible and dismissible. Mutually exclusive with native delivery. Default off, no use to bypass system notification denial or Focus. There is no general reliable public API to read every system Focus state; if respecting Focus cannot be ensured, keep native-only and report the limitation rather than using private APIs. Explicit user quiet hours/manual pause always apply. Test multiple displays, Spaces, Reduce Motion. Native notifications remain the fallback.

### 4.5 Manual counter
Choose phrase, input count (default 1), `تسجيل` / Log. Cap session count at remaining target (show result), support manual-only activity outside a plan separately in history. If pending batch overlaps with manual count, adjust or cancel it and issue a new ID/version to avoid double credit. Optional undo last manual event with explicit confirmation and audited reversal; not needed for P0. Show keyboard shortcuts, e.g. configurable local shortcut for Done; global shortcut optional only if reliable and non-conflicting, no unnecessary accessibility permission.

### 4.6 History and stats (PDF p. 6)
Today, last 7 days, lifetime counts; 7-day chart; per-phrase completed/target for today's plan; previous sessions and date filter; date groups based on local timezone at event time. No points, ranks, streak pressure, or social comparison. Empty/zero data should be clear. Count completed events only, not delivered reminders. Avoid conflating manual-only counts with a specific session progress. Support accessible chart values as text/table. Example design data: today 420; weekly chart 500,600,450,600,300,370,420 = 3,240; lifetime 24,850. Daily example: 100,80,70,60,60,30,20 out of targets 100,100,100,100,100,50,50.

### 4.7 Presets, settings, routine (PDF p. 7)
- Personal presets: morning 100 / 2h, work 600 / 8h, evening 200 / 3h, custom. These are just personal organizational templates, not prescribed morning/evening adhkar. User can duplicate/edit/delete; example presets allocate counts explicitly (morning 25 each of first four; work seed targets above; evening 50 each of first four).
- Settings: Language Arabic/English; Appearance System/Light/Dark; Menu Bar display; Launch at Login; Notifications permission/status/test (test must never count); silent sound; snooze interval; auto-pause on sleep/inactive session (default on); quiet hours optional; reminder style (native default); configurable shortcut; daily routine opt-in with local start time and selected preset; history/reset with destructive confirmation; About/Quit.
- Daily routine: one session at most per routine/local calendar day; user opts in. At scheduled start while app available, create only if no active session; if absent/asleep, offer resume/start on return, never backfill reminders or create duplicates. If an active plan overlaps, keep it and show nonintrusive notice; no automatic replacement. Use calendar/timezone-aware logic; do not treat 24h as a calendar day. Never count without confirmation.

## 5. Scheduling contract (deterministic, testable)

Terminology: phrase target T_i, confirmed C_i, remaining R_i = max(0, T_i - C_i), requested batch size B (Single forces B=1). Batch count N = sum(ceil(R_i/B)) for remaining positive phrases. Total = sum targets; completed = sum credited events. A reminder always contains one phrase and a count `min(B, R_i)`; Smart Mix changes phrase order, not the count. Never make a mixed-phrase notification ambiguous.

**Example:** 600 across the seven seed targets, duration 480 minutes, B=10 -> 60 batches, 8-minute initial spacing. 120 across 4 phrases with 30 each, 6h, B=5 -> 24 batches, 15-minute spacing. Non-divisible example [12,7] B=5 -> 5 batches [5,5,2;5,2], total 19.

Scheduling decisions for v1 (explicit implementation assumptions):
- Session duration measures **active elapsed time**; explicit pause, sleep or inactive session freezes it when auto-pause is enabled. The projected wall-clock end therefore moves forward. Persist timestamps and remaining active budget, not a decrementing in-memory timer. Use injected clock + persisted deadlines; monotonic time for in-process elapsed tracking, wall-clock timestamps for reconstruction. Calendar/timezone changes must not create duplicates; avoid negative elapsed on clock rollback. On unexpected termination, do not assume user was reciting or active; restore paused and offer Resume. Graceful quit persists and cancels pending reminders; launch-at-login does not override a user's ended session.
- Initial due = start + duration/N (not immediate). Recompute after completion, skip/expiry, snooze completion, resume, or edit using remaining active duration / remaining batches. The final batch is nominally due at end; allow pending final batch to be confirmed, then finish. If time budget expires with unmet targets, state `timeExpired` / incomplete (no catch-up storm); offer extend time or finish with actual counts. If final pending is dismissed/expired, finish incomplete. Do not force success at deadline.
- At most one logical pending reminder and at most one scheduled native request for session; no large notification queue. Stable UUID per batch with generation/version for replacements. `scheduled -> presented/pending -> confirmed | snoozed | skipped | expired | canceled`. Native delivery is best-effort; never rely on a delivered callback to prove recitation. At due, mark pending in persisted state even if OS hides banner; next deadline determines expiry (suggest max(2 min, planned interval), bounded by session end except a final-batch grace window of up to 5 min). Keep pending confirmable from menu bar. A missed batch stays in remaining and is redistributed; never double schedule. Snoozed reminder may extend past end only through explicit extension; otherwise expire incomplete.
- Smart Mix: deterministic round-robin across enabled phrases in saved order, skipping exhausted phrases; rotate cursor after successful confirmation or skip/expiry. Grouped processes list order until remaining for that phrase is zero. Single uses rotation, one each. No randomness in v1; ensure no starvation. On recompute, do not mutate confirmed counts. Manual entries are atomic and invalidate stale reminder IDs if affected.
- Minimum cadence: warn before start if initial interval <2 min; allow explicit override. After missed reminders, never compress below 2 min unless user opted into frequent reminders. If there is insufficient time, show `on track` vs `may finish incomplete`, suggest extension or a larger batch; do not silently extend or flood. For an accepted short cadence, still enforce a sane floor (suggest 15 s) and validate plan; no rapid back-to-back on wake.
- Pause: cancel scheduled notification and remove matching delivered item; store pending batch as uncredited, invalidate stale action, freeze remaining active duration. Resume recomputes first due and no instant burst. Quiet hours suppress scheduling and freeze budget (same pause semantics), but do not auto-resume an explicit manual pause. Track pause reasons as a set. Sleep/inactive handling best effort via documented NSWorkspace notifications; no private lock detection; test exact supported events on target OS. Native Focus can suppress/delay delivery; app cannot guarantee observing Focus or freezing timer for it; missed reminders rebalanced as above.
- Notification permission denied/revoked: surface status; cancel notifications and pause automatic reminder scheduling, manual count remains usable. On regrant, explicit resume or normal user action. No unsolicited workaround.
- Completion: `completed` only if all targets credited. Explicit End: retain actual completed counts, no future scheduled reminders. Daily history immutable except explicit user deletion. New session requires explicit start or opted-in routine; no overlapping sessions.

## 6. Native architecture

Assumption: macOS 14+ minimum (SwiftData), Apple silicon supported, universal if feasible. Check actual installed Xcode/SDK and available target; do not claim builds or notifications work until tested on real macOS. No third-party runtime dependencies unless justified. Swift + SwiftUI + AppKit only where needed. MenuBarExtra `.window` style or NSStatusItem/NSPopover if required for reliable behavior; choose one and document reason. Accessory app (`LSUIElement`) / activation policy; avoid Dock on normal run; Settings may be a normal window. Use `UserNotifications` categories/action delegate with proper app lifecycle setup; `SMAppService.mainApp` for launch at login and handle `.requiresApproval`/denial. SwiftData local store, `@AppStorage`/UserDefaults for simple preferences. No networking entitlement needed. Keep permission requests explicit and minimize privileges.

Suggested source structure:
```text
Dhikr/
  App/                 DhikrApp, AppDelegate, app lifecycle
  Domain/              Phrase, Plan, Session, Reminder, CompletionEvent, Scheduler
  Data/                SwiftData models, repositories, migrations, SettingsStore
  Services/            NotificationService, LoginItemService, ActivityMonitor, Clock
  Features/            Onboarding, MenuBar, PlanEditor, Reminder, ManualCounter,
                       History, Presets, Settings
  DesignSystem/        semantic tokens, reusable components, RTL helpers
  Resources/           Assets.xcassets, Localizable.xcstrings
DhikrTests/            scheduler, persistence, action idempotency, dates, localization
```
Use protocol boundaries for clock, notification adapter, repositories and activity monitor. Domain scheduler pure deterministic Swift, independent from UI and notification APIs. Use a single serialized state coordinator (actor or main-actor orchestrator with controlled persistence) for notification delegate actions, UI, sleep/wake and timers. Persist before scheduling; reconcile persisted IDs with OS pending/delivered notifications on launch/resume; remove stale items; ensure action transitions are atomic/idempotent and recoverable if scheduling fails. Request no network, microphone, speech recognition, private APIs, or always-on daemon. Avoid busy timers; only one next-due task and coarse countdown display updates when visible. Debug logs must omit personal phrase content by default.

## 7. Data model

Use UUID identifiers, local timestamps (Date + timezone ID for reporting), explicit enums and schema version. Store phrase/target snapshots per session, so later editing does not change history.

| Entity | Key fields |
|---|---|
| Phrase | id, textAr, optional textEn, isCustom, sortOrder, createdAt |
| Preset | id, name, ordered target entries (phrase ID + snapshot + target), durationSeconds, batchSize, mode |
| Session | id, optional presetId, startedAt, endedAt?, state, totalDurationSeconds, remainingActiveSeconds, lastActiveAt?, pauseReasons, rotationCursor, planRevision, timezoneId |
| SessionTarget | id, sessionId, phraseId?, phraseSnapshot, targetCount, sortOrder |
| Reminder | id, sessionId, targetId, phraseSnapshot, count, dueAt, expiresAt?, state, generation, notificationRequestId, snoozedUntil?, handledAt? |
| CompletionEvent | id, sessionId?, targetId?, phraseSnapshot, count, source (notification/manual), reminderId?, generation?, createdAt, timezoneId, reversalOf? |
| Routine | id, presetId, localStartTime, enabled, lastRunLocalDateKey |
| Preferences | language, appearance, displayMode, silent, snoozeMinutes, loginEnabled, autoPause, quietHours, reminderStyle, shortcut, onboardingComplete |

Confirmed counts derive from credited events (or maintained transactional cache verified against events); unique logical reminder completion prevents duplicates even when multiple generation callbacks arrive. Persist a session transition and event together. Keep data on device, handle store failures gracefully (do not claim success on failed write). No telemetry. Include explicit destructive reset confirmation; export/import optional future. Local backups may include app data under normal OS backup rules; don't claim encryption beyond OS protections.

## 8. Test and acceptance criteria

- Clean build with `xcodebuild` (document project/scheme and exact commands), unit tests passing. App launches as menu-bar-only; popover, Settings, Quit accessible. Arabic and English strings localized, right-to-left layouts correct, no clipped text at large text sizes, light/dark and Reduce Motion verified.
- Seed example 600 / 8h / 10 => 60 batches / 8 min; 120 / 6h / 5 => 24 / 15 min; uneven targets, zero excluded, invalid values rejected; Single/Grouped/Smart Mix exact totals and no starvation.
- Duplicate Done, stale action after edit/pause, manual + pending, Snooze multiple times, skip, missed, denied/revoked permission, timer expiration, final batch grace, session restart, process termination and reconciliation, sleep/wake, clock rollback, timezone/DST, quiet hours/manual pause interactions, routine once per local date, data persistence across restart, no overcount, no queue storm. Inject fake clock and fake notifier for repeatable tests; use no actual wait in unit tests.
- Test native reminder/action manually on real macOS with permission, no sound mode, Focus and banners/alerts, click behavior, multi-display, notification permission denied, launch-at-login approvals. Report OS limitations honestly. Provide a debug-only `send test reminder` and accelerated demo clock that cannot pollute production history; test notification must not credit a real session.
- Statistics sum exact events; 7-day chart zero states and date boundary; no data transmitted. Native Focus respected by native delivery; optional panel disabled if Focus compliance cannot be assured.
- Provide README installation/run instructions, minimum OS, build/test commands, manual QA checklist, data model, documented implementation decisions, remaining limitations, no fake completion claims. App name and Arabic strings reviewed visually.

## 9. Suggested implementation milestones

1. Inspect repository, Xcode/Swift environment. Create native macOS target if none; baseline build and app shell. Set localization, icon, theme.
2. Pure domain models + scheduler tests + persisted session state. Build editor and schedule preview, menu-bar dashboard and manual logging.
3. Native notifications/action coordinator, permissions, snooze, cancellation, sleep/inactivity, recovery, state reconciliation. Test accelerated and manual.
4. History, presets, settings, daily routine, launch at login, accessibility, light/dark, RTL. Add optional custom panel only after verifying OS constraints; do not block release on it.
5. Run build/tests, manual smoke test where possible, polish visual fidelity to PDF, README + known limitations and next steps. Keep the app local, native and usable throughout.

## 10. Official technical references

- Apple MenuBarExtra: https://developer.apple.com/documentation/swiftui/menubarextra
- Apple UserNotifications: https://developer.apple.com/documentation/usernotifications
- Apple SMAppService: https://developer.apple.com/documentation/servicemanagement/smappservice
- Apple NSWorkspace: https://developer.apple.com/documentation/appkit/nsworkspace
- Apple SwiftData: https://developer.apple.com/documentation/swiftdata
- Apple Focus: https://developer.apple.com/documentation/appintents/focus/ (app-specific Focus filters are not universal Focus-state detection)

Design decisions added to make the accepted concept implementable: macOS 14+, active-time duration semantics, balanced deterministic ordering, one pending batch, 2-minute cadence warning, native-only default, explicit incomplete end, persisted event ledger. These are proposed defaults, configurable where noted, not previously mandated user requirements.
