<div align="center">

<img src="docs/screenshots/app-icon.png" alt="Dhikr for Mac app icon" width="128" height="128">

# ذِكْر — Dhikr for Mac

**A calm, Arabic-first menu-bar companion that gently reminds you to remember Allah throughout your day — one click, back to work.**

<p>
  <img src="https://img.shields.io/badge/macOS-14%2B-193E35?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5-F05138?logo=swift&logoColor=white" alt="Swift 5">
  <img src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0D96F6" alt="SwiftUI + AppKit">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License: MIT"></a>
  <img src="https://img.shields.io/badge/100%25-Offline-193E35" alt="100% offline">
  <img src="https://img.shields.io/badge/Tracking-None-50866C" alt="No tracking">
</p>
<p>
  <a href="https://github.com/AmrZakiii/dhikr-mac/releases"><img src="https://img.shields.io/github/v/release/AmrZakiii/dhikr-mac" alt="Latest Release"></a>
  <a href="https://github.com/AmrZakiii/dhikr-mac/actions/workflows/ci.yml"><img src="https://github.com/AmrZakiii/dhikr-mac/actions/workflows/ci.yml/badge.svg" alt="CI Status"></a>
  <a href="https://github.com/AmrZakiii/dhikr-mac/stargazers"><img src="https://img.shields.io/github/stars/AmrZakiii/dhikr-mac?style=social" alt="GitHub Stars"></a>
</p>

<p>
  <a href="#download--install">Download</a> ·
  <a href="#features">Features</a> ·
  <a href="#screenshots">Screenshots</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="#contributing">Contributing</a> ·
  <a href="#العربية">العربية</a>
</p>

</div>

---

## Why Dhikr?

Hours at a desk pass quickly, and it is easy to go a whole workday without pausing to remember Allah. **ذِكْر (Dhikr)** sits quietly in your macOS menu bar, splits the personal dhikr targets you choose into small, manageable batches across your active time, and sends gentle native reminders you can confirm in a single click.

- **Honest confirmation:** Progress records only what you explicitly confirm reciting — it is never inferred from elapsed time, notification delivery, dismissal, or speech.
- **Organizational, not prescriptive:** Suggested phrases, numerical targets, and routine labels are simply personal organizational examples — never religious prescriptions or claims of Sunnah counts.
- **Zero pressure:** No streaks, points, leaderboards, badges, or moral judgment — just a calm companion for your remembrance.

## Screenshots

<div align="center">
<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/popover-active-ar-dark.png" alt="Active session menu-bar popover in Arabic dark mode" width="360"><br>
      <sub>Active session popover (Arabic · Dark)</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/popover-pending-ar-light.png" alt="Pending reminder card in menu-bar popover in Arabic light mode" width="360"><br>
      <sub>Pending reminder card (Arabic · Light)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/popover-idle-en-light.png" alt="Idle session setup in menu-bar popover in English light mode" width="360"><br>
      <sub>Quick session setup (English · Light)</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/onboarding-welcome-ar-dark.png" alt="First-launch onboarding welcome screen in Arabic dark mode" width="360"><br>
      <sub>First-launch onboarding (Arabic · Dark)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/main-history-ar-light.png" alt="History view with 7-day chart and per-phrase progress in Arabic light mode" width="360"><br>
      <sub>History &amp; 7-day chart (Arabic · Light)</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/main-history-en-dark.png" alt="History view with today, 7-day, and lifetime statistics in English dark mode" width="360"><br>
      <sub>History &amp; statistics (English · Dark)</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/main-presets-ar-light.png" alt="Personal presets list in Arabic light mode" width="360"><br>
      <sub>Personal presets (Arabic · Light)</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/main-settings-en-light.png" alt="Settings window in English light mode" width="360"><br>
      <sub>Settings &amp; preferences (English · Light)</sub>
    </td>
  </tr>
</table>
</div>

## Features

**Menu Bar & Sessions**
- **Calm menu-bar popover:** Lives in the menu bar (`LSUIElement`, no Dock icon) with a progress ring, completed/remaining counts, next phrase, and live countdown. Choose icon-only, progress (`completed/total`), or next-reminder countdown in the menu bar.
- **Flexible plan editor:** Configure per-phrase targets, toggle seed phrases, or add custom Arabic/English phrases with full diacritic support and clean multi-line wrapping. Live schedule preview calculates total recitations, batch count, approximate interval, and warns before starting frequent schedules.
- **Three scheduling modes:** **Smart Mix** (deterministic round-robin rotation across enabled phrases), **Grouped** (completes one phrase at a time in order), and **Single** (one recitation per reminder).

**Reminders & Confirmation**
- **Persistent reminder popup (new in 1.1):** Each reminder drops down from the menu-bar icon as a small card and stays on screen — across Spaces and full-screen apps, without stealing focus — until you choose **Done**, **Snooze** or **Skip**. Toggle it in Settings → Reminders.
- **Native macOS notifications:** Delivered through `UNUserNotificationCenter` with **Done** (`تم الذكر`) and **Snooze** (`5 / 15 / 30 min`) actions, optional silent mode, and at most one live reminder at a time (no notification queue storms).
- **Always-reachable pending card + `⌘↩`:** Due reminders remain accessible in the menu-bar popover with Done, Snooze, and Skip actions and a toggleable local **`⌘↩`** Done shortcut — so dismissing a banner never hides your reminder.
- **Manual counter:** Log recitations manually during an active or paused session (automatically adjusting or reissuing overlapping pending reminders to prevent double credit) or standalone outside any session.

**Life-Aware Pauses & Reliability**
- **Pause, resume & quiet hours:** Pause and resume manually, auto-pause on system sleep, display sleep, screen lock, or fast user switch, and configure midnight-wrapping **Quiet Hours**. Waking up or leaving quiet hours never overrides an explicit manual pause.
- **Crash- & quit-safe sessions:** Active duration is tracked as a persisted time budget rather than an in-memory countdown. A clean quit followed by a relaunch within 10 minutes (e.g. an app update) resumes the running session automatically; after a crash or a longer gap, unfinished sessions restore paused (`launchRecovery`) with confirmed counts intact and orphan OS notifications cleared.

**History, Presets & Routine**
- **Honest history & stats:** View Today, 7-day, and Lifetime totals derived strictly from confirmed completion events, a 7-day bar chart with accessible text/table values, per-phrase progress, and previous sessions grouped by each event's local timezone.
- **Presets & daily routine:** Save, duplicate, and edit personal plan templates (seeded with Morning, Work, and Evening examples) and enable an optional calendar/DST-safe daily routine that triggers at most once per local day and never overwrites an active session.

**Language, Appearance & Accessibility**
- **Arabic-first (RTL) & English (LTR):** Switch languages at runtime without relaunching, with natural Arabic pluralization (`مرة واحدة` / `مرتين` / `مرات` / `مرة`) and tabular numerals.
- **Native macOS polish:** System, Light, and Dark appearances, opt-in **Launch at Login** (`SMAppService.mainApp`), VoiceOver labels, strengthened Increase Contrast borders/dividers, Reduce Motion support, and scalable text layouts.

## Download & Install

### From GitHub Releases (recommended)

1. Download **`Dhikr-1.1.3.zip`** (universal macOS binary: Apple silicon + Intel, requires **macOS 14.0+**) from the [GitHub Releases](https://github.com/AmrZakiii/dhikr-mac/releases) page.
2. Unzip the archive and move **`Dhikr.app`** into `/Applications` (recommended if you enable **Launch at Login**) or `~/Applications`.
3. Launch `Dhikr.app` and allow notifications when prompted during onboarding so reminders can be delivered.

> **First-launch Gatekeeper note:** Because this release is ad-hoc signed and not yet notarized with an Apple Developer ID, macOS Gatekeeper may block the first launch. Right-click **`Dhikr.app`** → **Open**, or allow it under **System Settings → Privacy & Security → Open Anyway**.

### Install from source

```zsh
git clone https://github.com/AmrZakiii/dhikr-mac.git
cd dhikr-mac
export DHIKR_SDK=$(xcrun --show-sdk-path)
zsh scripts/install.sh
```

`scripts/install.sh` builds a release `build/Dhikr.app` (pass `--rebuild` to force a fresh build), quits any running `Dhikr` instance, copies the bundle to `~/Applications/Dhikr.app`, and opens it.

## Privacy

- **100% offline, local-first:** No account, no network requests, no cloud sync, no AI, no analytics or telemetry, no subscriptions, and no advertising.
- **Minimal privileges:** Requests only macOS User Notifications (and optional Launch at Login). No networking, microphone, speech recognition, accessibility, or private API entitlements.
- **On-device storage:** Session history, phrases, presets, and routine settings live at `~/Library/Application Support/Dhikr/store.json`. Preferences are stored in `UserDefaults` under `app.dhikr.mac`. Standard macOS filesystem and backup protections apply.

## Build from Source

**Requirements:** macOS 14.0+ and Apple Command Line Tools (`swiftc`, `iconutil`, `codesign`) — **no Xcode required** (works with Xcode installed too).

By default, the build scripts target `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`. Override it for your installed SDK with `DHIKR_SDK`:

```zsh
export DHIKR_SDK=$(xcrun --show-sdk-path)
```

### Build

```zsh
# Release build (universal arm64 + x86_64, ad-hoc codesigned) -> build/Dhikr.app
zsh scripts/build-app.sh release

# Faster single-architecture build on Apple silicon
DHIKR_ARCHS=arm64 zsh scripts/build-app.sh release

# Debug build (enables DEBUG flags & accelerated demo mode)
zsh scripts/build-app.sh debug

# Fast type-check across DhikrCore + Dhikr (no linking)
zsh scripts/typecheck-ui.sh

# Regenerate vector AppIcon.iconset from scripts/IconRenderer.swift
zsh scripts/make-icon.sh
```

### Test

Run the full unit test suite (**71 tests** across 6 standard XCTest files via `scripts/xctest-shim/XCTestShim.swift`):

```zsh
zsh scripts/run-tests.sh
```

Or run only the pure domain tests:

```zsh
zsh scripts/run-domain-tests.sh
```

### Snapshots & Localization Check

```zsh
# Render registered SwiftUI views (ar/en × light/dark) to build/snapshots/*.png
zsh scripts/snapshot.sh
zsh scripts/snapshot.sh MenuBar   # optional filter

# Lint all .strings tables and verify ar/en key parity & code references
zsh scripts/check-strings.sh
```

### Demo Mode & Test Notifications

For fast end-to-end verification of reminders, snoozes, expiry, and session completion without waiting real minutes, build a debug binary and run with `DHIKR_DEMO_SPEED`:

```zsh
zsh scripts/build-app.sh debug
DHIKR_DEMO_SPEED=60 build/Dhikr.app/Contents/MacOS/Dhikr
```

- The clock runs at `DHIKR_DEMO_SPEED`× wall-clock speed (`60` = 1 simulated minute per real second).
- Persistence uses an isolated `~/Library/Application Support/Dhikr/store-demo.json` file (and separate heartbeat keys) so your production `store.json` is never modified.
- You can also trigger a **Test Notification** from Settings; test notifications are clearly labeled and never credit a session or history.

## Architecture

```mermaid
flowchart LR
    UI["SwiftUI + AppKit UI (MenuBarExtra, WindowManager)"] --> Coord["SessionCoordinator (@MainActor · persist-before-effects)"]
    Coord --> Engine["SessionEngine (Pure Foundation state machine)"]
    Coord --> Repo["DhikrRepository (JSONFileRepository · atomic store.json)"]
    Coord --> Notif["NotificationService (UNUserNotificationCenter)"]
    Coord --> System["ActivityMonitor & WakeTimer (NSWorkspace · wake timer)"]
```

### Key Decisions

- **Pure `SessionEngine` state machine:** All scheduling, budget accounting, batch selection, and action validation live in Foundation-only Swift (`DhikrCore/Domain`). Transitions return `[EngineEffect]` (`scheduleNotification`, `cancelNotification`) with zero I/O.
- **Persist-before-effects coordinator:** `SessionCoordinator` copies state, runs the engine transition, and writes atomically via `DhikrRepository` *before* publishing state or scheduling/canceling notifications. A failed write leaves state and notifications untouched.
- **Single live logical reminder:** At most one live reminder exists per session (stable `UUID` + incrementing `generation`, notification ID `uuid#generation`). Reissues and snoozes bump the generation and cancel the previous ID; duplicate or stale callbacks are harmless no-ops.
- **Active-time duration budget:** Tracks active elapsed time via `remainingActiveSeconds` and a `lastActiveAt` anchor (clock rollbacks clamp to `0`).
- **Cadence floors & final grace:** Default minimum interval is `120 s` (and minimum pending window); accepting a frequent plan lowers the floor to `15 s`. A pending final batch receives a `5 min` (`300 s`) grace window before the session closes as `timeExpired`.
- **Composable pause reasons & recovery:** Pause reasons are stored as `Set<PauseReason>` (`manual`, `sleep`, `inactive`, `quietHours`, `permissionDenied`, `launchRecovery`). Crash or quit restores active sessions paused at `min(now, lastHeartbeat ?? now)` (a clean quit with relaunch inside `SessionCoordinator.autoResumeWindow` = 10 min auto-resumes) and purges orphan OS notifications via `reconcile(liveRequestIds:)`.
- **Notifications + persistent popup:** Native `UNUserNotificationCenter` delivery (sound, Notification Center, Focus-aware) is paired with an optional non-activating floating panel (v1.1) that stays until the reminder is answered. Note: the popup is shown even during Focus, because macOS offers no public API to read Focus state; turn it off in Settings if you prefer banners only.
- **Repository boundary (`JSONFileRepository`):** Atomic `StoreFile` (`schemaVersion: 1`) at `~/Library/Application Support/Dhikr/store.json` with corruption quarantine (`store.corrupt-<timestamp>.json`). Isolating persistence behind `DhikrRepository` enables adding a `SwiftDataRepository` later without changing domain or UI code.
- **Menu-bar UI & windowing:** SwiftUI `MenuBarExtra(.window)` for the popover and an AppKit `WindowManager` (`NSWindow` + `NSHostingController`) for Onboarding and Main windows so activation works reliably from an `LSUIElement` accessory app.

### Project Structure

```text
.
├── docs/
│   ├── SPEC.md                          # Product specification (functional source of truth)
│   ├── CONTRACT.md                      # Module ownership, engine semantics, and coordinator API
│   ├── QA_CHECKLIST.md                  # Manual macOS verification checklist
│   ├── RELEASE_NOTES_v1.0.0.md          # v1.0.0 release notes
│   ├── RELEASE_NOTES_v1.1.0.md          # v1.1.0 release notes
│   ├── RELEASE_NOTES_v1.1.1.md          # v1.1.1 release notes
│   ├── RELEASE_NOTES_v1.1.2.md          # v1.1.2 release notes
│   ├── RELEASE_NOTES_v1.1.3.md          # v1.1.3 release notes
│   ├── design/DHIKR_Design.pdf          # Visual design reference
│   ├── development/                     # Implementation plan & kickoff notes
│   └── screenshots/                     # App renders used in documentation
├── scripts/
│   ├── build-app.sh                     # Compiles DhikrCore + Dhikr into ad-hoc signed build/Dhikr.app
│   ├── install.sh                       # Installs build/Dhikr.app to ~/Applications and launches it
│   ├── run-tests.sh                     # Runs all DhikrCoreTests (71 tests) via XCTest shim
│   ├── run-domain-tests.sh              # Runs Domain*Tests via XCTest shim
│   ├── check-strings.sh                 # Lints .strings tables and verifies ar/en parity & usage
│   ├── typecheck-ui.sh                  # Fast swiftc -typecheck across DhikrCore + Dhikr
│   ├── snapshot.sh                      # Renders SwiftUI snapshots (ar/en × light/dark)
│   ├── make-icon.sh                     # Generates Dhikr/Resources/AppIcon.iconset via IconRenderer.swift
│   └── xctest-shim/XCTestShim.swift     # Minimal XCTest stand-in for Command Line Tools builds
├── DhikrCore/                           # Foundation-only core (compiled into the app)
│   ├── Domain/                          # Models, PlanMath, Scheduler, SessionEngine
│   ├── Coordinator/                     # Protocols, SessionCoordinator, QuietHours, RoutineEvaluator, HistoryStats
│   └── Persistence/                     # JSONFileRepository, InMemoryRepository
├── DhikrCoreTests/                      # Standard XCTest suite (71 tests across 6 files)
└── Dhikr/                               # Native macOS app (SwiftUI + AppKit, LSUIElement)
    ├── App/                             # DhikrApp, AppDelegate, AppEnvironment, WindowManager, SnapshotIndex
    ├── DesignSystem/                    # Theme tokens, adaptive colors, components, template MenuBarIcon
    ├── Services/                        # NotificationService, LoginItemService, ActivityMonitor, WakeTimer,
    │                                    # SettingsStore, L10n, Formatters, DemoClock
    ├── Features/                        # Onboarding, MenuBar, PlanEditor, ManualCounter,
    │                                    # History, Presets, Settings, MainWindow
    └── Resources/                       # Info.plist, AppIcon.iconset, {ar,en}.lproj/*.strings
```

<details>
<summary><strong>Data model reference</strong> (<code>DhikrCore/Domain/Models.swift</code>)</summary>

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

</details>

## Roadmap

These are ideas for future releases — **contributions and thoughtful proposals are warmly welcome**:

- [ ] Xcode project (`xcodebuild test`) and `SwiftDataRepository` (with one-time import from `store.json`)
- [ ] Developer ID signed & notarized builds + Homebrew Cask
- [ ] Verified morning/evening adhkar library with authentic primary sources (scholar-reviewed)
- [ ] More languages (Urdu, Turkish, Indonesian, Malay, French, Bahasa, and others)
- [x] Persistent floating reminder panel (v1.1)
- [ ] macOS Widgets and Shortcuts integration
- [ ] Opt-in iCloud sync

## Contributing

Contributions of all kinds are welcome — code, translations, accessibility improvements, unit tests, and bug reports.

- Read [CONTRIBUTING.md](CONTRIBUTING.md) for setup instructions, architecture rules (`DhikrCore` stays Foundation-only), localization workflow, and our religious-content policy.
- **Great places to start:** adding a new language translation, improving VoiceOver/accessibility, or expanding edge-case tests in `DhikrCoreTests/`.
- Please follow our [Code of Conduct](CODE_OF_CONDUCT.md).
- To report a security issue privately, see [SECURITY.md](SECURITY.md).

## العربية

<div dir="rtl">

### ما هو «ذِكْر»؟

**ذِكْر** هو تطبيق ماك أصلي هادئ يعمل من شريط القوائم، صُمّم ليذكّرك بلطف بذكر الله أثناء عملك اليومي على جهاز ماك — نقرة واحدة وتعود لعملك. تختار الأذكار التي تريدها وتحدّد هدفك الشخصي ومدة الجلسة، فيوزّع التطبيق دفعات صغيرة ومتوازنة عبر وقتك النشط ويرسل لك إشعارات أصلية لطيفة لتأكيد ما رددته.

لا يُحتسب أي ذكر إلا بعد تأكيدك الصريح، ولا يُستنتج من مرور الوقت أو إغلاق الإشعار. الأعداد المقترحة والخطط الافتراضية مجرد أمثلة تنظيمية شخصية وليست أحكامًا شرعية أو التزامات، ولا توجد نقاط أو سلاسل ضغط أو مقارنات.

### أبرز المميزات

- **شريط قوائم هادئ:** نافذة منبثقة أنيقة بحلقة تقدّم والذكر القادم والعدّ التنازلي، دون أيقونة في شريط Dock.
- **خطة مرنة وأذكار مخصّصة:** عدّل أهدافك لكل ذكر، أضف أذكارك الخاصة بالتشكيل الكامل، واختر بين **التوزيع الذكي (Smart Mix)** أو **المجمّع** أو **المفرد**.
- **إشعارات ماك الأصلية + بطاقة معلّقة:** أزرار **تم الذكر** و**تأجيل (5 / 15 / 30 دقيقة)**، وبطاقة واضحة داخل التطبيق مع اختصار **`⌘↩`** حتى لا يضيع التذكير إذا أُغلق الإشعار.
- **عدّاد يدوي:** سجّل ما تردّده يدويًا داخل الجلسة أو خارجها دون احتساب مزدوج.
- **إيقاف ذكي وساعات هادئة:** إيقاف واستئناف يدوي، إيقاف تلقائي عند النوم أو قفل الشاشة، وساعات هادئة اختيارية.
- **حفظ آمن للجلسات:** استعادة الجلسة في حالة إيقاف مؤقت عند الإغلاق أو التوقف المفاجئ دون فقدان ما أُنجز.
- **السجل والإحصاءات والقوالب:** إحصاءات اليوم وآخر 7 أيام والإجمالي الكلي، ورسم بياني واضح، وقوالب شخصية وروتين يومي اختياري.
- **العربية أولًا + الإنجليزية:** تبديل فوري للغة دون إعادة تشغيل، مع دعم الوضع الفاتح والداكن و**التشغيل عند بدء النظام** وميزات إمكانية الوصول.

### التحميل والتثبيت

1. حمّل ملف **`Dhikr-1.1.3.zip`** من صفحة [الإصدارات على GitHub](https://github.com/AmrZakiii/dhikr-mac/releases) (يعمل على **macOS 14.0 فأحدث**، نسخة شاملة لـ Apple silicon وIntel).
2. فكّ الضغط وانقل **`Dhikr.app`** إلى مجلد **التطبيقات (`/Applications`)**.
3. **ملاحظة عند التشغيل الأول:** التطبيق موقّع محليًا (ad-hoc) ولم يُوثّق بعد بشهادة Apple Developer ID، لذا قد يعرض macOS Gatekeeper تنبيهًا في المرة الأولى. انقر بزر الفأرة الأيمن على **`Dhikr.app`** ثم اختر **فتح (Open)**، أو اسمح له من **إعدادات النظام ← الخصوصية والأمن ← فتح على أي حال**.
4. اسمح بالإشعارات عند الطلب لتصلك التذكيرات.

### الخصوصية

يعمل «ذِكْر» **محليًا بالكامل ودون إنترنت**: لا حساب، لا اتصال بالشبكة، لا تتبّع، لا إعلانات، ولا اشتراكات. تُحفظ بياناتك فقط على جهازك في `~/Library/Application Support/Dhikr/store.json`.

### المساهمة

نرحّب بمساهماتكم في الترجمة وتحسين إمكانية الوصول والاختبارات وتطوير التطبيق — راجع دليل المساهمة في [CONTRIBUTING.md](CONTRIBUTING.md).

</div>

## Known Limitations

- **Ad-hoc signed, not notarized:** First launch may require right-click → **Open** or **System Settings → Privacy & Security → Open Anyway**. **Launch at Login** (`SMAppService.mainApp`) may require approval in **System Settings → General → Login Items** and works most reliably when installed in `/Applications` or `~/Applications`.
- **Intel (`x86_64`) untested on Intel hardware:** The universal release binary includes both `arm64` and `x86_64` slices, but it has not yet been run on an Intel Mac.
- **Notification action buttons:** macOS reveals **Done** and **Snooze** buttons when a notification banner is expanded (or when Dhikr's notification style is set to **Alerts** in System Settings). Any pending reminder is always reachable in the menu-bar popover.
- **Notification tap behavior:** Clicking a delivered notification opens the popover/pending card on a best-effort basis; it never marks a reminder done automatically.
- **Focus / Do Not Disturb:** System Focus may suppress or delay banners. Because macOS provides no public API to observe arbitrary Focus states, the active session timer does not pause for Focus; any missed reminders stay in your remaining count and redistribute without catch-up bursts.
- **Numerals:** Counters render Western digits (`0–9`) in both Arabic and English for consistency and legibility.
- **Persistence & build tooling:** Uses `JSONFileRepository` and Command Line Tools scripts (`scripts/build-app.sh`, `scripts/run-tests.sh`) rather than an Xcode project and SwiftData target.
- **Manual GUI verification:** UI flows, native notifications, sleep/wake, Focus, and Launch at Login are verified manually — see [docs/QA_CHECKLIST.md](docs/QA_CHECKLIST.md).

## Acknowledgements

- Built exclusively on native Apple frameworks (`Swift`, `SwiftUI`, `AppKit`, `UserNotifications`, `ServiceManagement`) with zero third-party runtime dependencies.
- Built with AI-assisted development (Claude Code orchestrating specialized engineering agents).

## License

Released under the [MIT License](LICENSE) — Copyright © 2026 Amr Zaki.

---

<p align="center">
  <strong>جزاكم الله خيرًا</strong> — if Dhikr helps you remember Allah in your day, please ⭐ the repo and share it so others benefit.
</p>
