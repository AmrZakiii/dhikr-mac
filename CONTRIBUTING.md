# Contributing to ذِكْر — Dhikr for Mac

Thank you for your interest in contributing to **ذِكْر (Dhikr)**! Whether you are fixing a bug, adding a language translation, improving VoiceOver accessibility, writing tests, or proposing a thoughtful feature, your help benefits people trying to keep remembrance of Allah woven gently into their day.

Please also read our [Code of Conduct](CODE_OF_CONDUCT.md) and [Security Policy](SECURITY.md).

---

## Development Setup (No Xcode Required)

Dhikr builds and runs its full unit test suite using Apple Command Line Tools alone (macOS 14.0+):

```zsh
git clone https://github.com/AmrZakiii/dhikr-mac.git
cd dhikr-mac
export DHIKR_SDK=$(xcrun --show-sdk-path)
```

> **Note:** Build scripts default to `/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`. Setting `DHIKR_SDK=$(xcrun --show-sdk-path)` works with either Command Line Tools or a full Xcode installation.

### Essential Commands

```zsh
# Run all unit tests (71 tests across DhikrCoreTests/)
zsh scripts/run-tests.sh

# Run only pure domain/scheduler tests
zsh scripts/run-domain-tests.sh

# Lint .strings tables and verify ar/en key parity & code references
zsh scripts/check-strings.sh

# Fast type-check across DhikrCore + Dhikr (no linking)
zsh scripts/typecheck-ui.sh

# Render SwiftUI snapshots across ar/en × light/dark to build/snapshots/*.png
zsh scripts/snapshot.sh
zsh scripts/snapshot.sh MenuBar   # optional view name filter

# Build release app bundle -> build/Dhikr.app (ad-hoc signed)
zsh scripts/build-app.sh release

# Faster single-architecture build on Apple silicon
DHIKR_ARCHS=arm64 zsh scripts/build-app.sh release

# Build debug app (enables accelerated demo clock: DHIKR_DEMO_SPEED=60)
zsh scripts/build-app.sh debug

# Regenerate vector AppIcon.iconset from scripts/IconRenderer.swift
zsh scripts/make-icon.sh
```

For GUI, notification, sleep/wake, Focus, and Launch at Login verification, follow [docs/QA_CHECKLIST.md](docs/QA_CHECKLIST.md).

---

## Project Structure & Architecture Rules

Read [docs/SPEC.md](docs/SPEC.md) (product intent & functional specification) and [docs/CONTRACT.md](docs/CONTRACT.md) (exact scheduling and coordinator semantics) before making non-trivial changes.

```text
DhikrCore/          Foundation-only pure domain, coordinator, and persistence
  Domain/           Models, PlanMath, Scheduler, SessionEngine (zero I/O)
  Coordinator/      Protocols, SessionCoordinator, QuietHours, RoutineEvaluator, HistoryStats
  Persistence/      JSONFileRepository, InMemoryRepository
DhikrCoreTests/     Standard XCTest suite (no host app, fake clock & notifier)
Dhikr/              Native macOS app (SwiftUI + AppKit, LSUIElement)
  App/              Entry point, AppDelegate, AppEnvironment, WindowManager, SnapshotIndex
  DesignSystem/     Semantic theme tokens, adaptive colors, reusable controls, MenuBarIcon
  Services/         NotificationService, LoginItemService, ActivityMonitor, WakeTimer,
                    SettingsStore, L10n, Formatters, DemoClock
  Features/         Onboarding, MenuBar, PlanEditor, ManualCounter,
                    History, Presets, Settings, MainWindow
  Resources/        Info.plist, AppIcon.iconset, {ar,en}.lproj/*.strings
```

### Hard Invariants

1. **`DhikrCore` stays Foundation-only and pure:** Do **not** import `SwiftUI`, `AppKit`, `UserNotifications`, `ServiceManagement`, or `SwiftData` inside `DhikrCore/`. All scheduling and state transitions in `SessionEngine` must remain deterministic and side-effect-free (returning `[EngineEffect]`).
2. **Respect the scheduler contract:** All session accounting, single-live-reminder invariants (`uuid#generation`), persist-before-effects ordering, cadence floors (`120 s` default / `15 s` frequent), and pause-reason semantics are defined in [docs/CONTRACT.md](docs/CONTRACT.md).
3. **Tests are required for core changes:** Any modification to `DhikrCore/` (scheduler, state machine, coordinator, quiet hours, routine evaluation, history stats, or persistence) **must** include unit tests in `DhikrCoreTests/` using injected fake clocks/notifiers with zero real-time sleeping.
4. **Every UI string goes through `L10n`:** Never hardcode user-visible text in views. Add matching keys to both `Dhikr/Resources/ar.lproj/<Table>.strings` and `Dhikr/Resources/en.lproj/<Table>.strings` (and any other shipped `.lproj` folders), and verify with `zsh scripts/check-strings.sh`.
5. **Verify RTL and Light/Dark visually:** Whenever you modify UI, run `zsh scripts/snapshot.sh` and inspect the rendered PNGs in `build/snapshots/` for both Arabic (RTL) and English (LTR) in Light and Dark modes. Never reverse numeric sequences manually.
6. **Zero third-party dependencies & 100% offline:** Do not add third-party runtime packages, network requests, analytics, telemetry, or private macOS APIs.

---

## Coding Style

- Write clean, idiomatic Swift 5 using native SwiftUI and AppKit only where SwiftUI has gaps (such as `NSWindow` activation in an `LSUIElement` accessory app or `NSWorkspace` notifications).
- Use semantic tokens from `Dhikr/DesignSystem/` so **Light/Dark**, **Increase Contrast**, and **Reduce Motion** work automatically.
- Keep debug logs free of personal user phrases by default.
- Keep pull requests focused and small; separate refactoring from behavior changes when possible.

---

## Commit & Pull Request Process

1. Fork the repository and create a topic branch from `main` (e.g., `fix/quiet-hours-boundary` or `l10n/turkish`).
2. Write clear, descriptive commit messages explaining *what* changed and *why*.
3. Before opening a PR, verify locally:
   - `zsh scripts/run-tests.sh` passes with 0 failures.
   - `zsh scripts/check-strings.sh` prints `STRINGS OK`.
   - `zsh scripts/snapshot.sh` renders cleanly for any UI changes (attach relevant before/after screenshots to your PR).
   - `DHIKR_ARCHS=arm64 zsh scripts/build-app.sh release` builds cleanly.
4. Open a pull request against `main` and complete the checklist in the PR template.

---

## Translation Guide

Contributions for new languages (such as Urdu, Turkish, Indonesian, Malay, French, Bahasa, and others) and improvements to existing Arabic/English copy are very welcome!

To add a new language (`<lang>`, using its standard BCP-47 / Apple `.lproj` code, e.g., `tr`, `ur`, `id`, `fr`):

1. **Create the `.lproj` tables:** Copy `Dhikr/Resources/en.lproj/` to `Dhikr/Resources/<lang>.lproj/` and translate all 7 `.strings` files:
   - `Common.strings`
   - `Onboarding.strings`
   - `Popover.strings`
   - `Plan.strings`
   - `Presets.strings`
   - `History.strings`
   - `Settings.strings`
   Preserve all format specifiers (`%@`, `%d`, `%lld`) and keep the Arabic app title `ذِكْر` intact where appropriate.
2. **Register the localization:** Add `<lang>` to `CFBundleLocalizations` in `Dhikr/Resources/Info.plist`.
3. **Add the `AppLanguage` case:** Update `enum AppLanguage` in `Dhikr/Services/SettingsStore.swift`, including:
   - `layoutDirection` (`.rightToLeft` for RTL languages like Arabic or Urdu, `.leftToRight` otherwise)
   - `locale`
   - Any language display label in Settings / Onboarding and localized plural formatting in `Dhikr/Services/Formatters.swift`.
4. **Lint and test:**
   - Lint every `.strings` file with `plutil -lint Dhikr/Resources/<lang>.lproj/*.strings`.
   - Update `scripts/check-strings.sh` if needed so CI validates the new language automatically.
   - Run `zsh scripts/snapshot.sh` (or launch the built app) and verify layout wrapping, truncation, and RTL/LTR alignment.

Open a [Translation issue](https://github.com/AmrZakiii/dhikr-mac/issues/new?template=translation.yml) first if you want to coordinate before translating!

---

## Religious-Content Policy

**ذِكْر** is designed as a calm, respectful organizational tool for Muslims of all backgrounds — not a religious authority:

- **No prescriptive claims:** Personal numerical targets, preset names (Morning, Work, Evening), and schedules are organizational examples only. Never describe suggested targets as Sunnah or religiously obligatory.
- **Faithful Arabic text:** Keep the Arabic app name strictly `ذِكْر` and preserve user-entered Arabic phrases, diacritics (تشكيل), and spacing faithfully without silently normalizing or equating distinct phrases.
- **Future curated adhkar libraries:** Any future addition of traditional adhkar collections (such as morning/evening adhkar) must cite authentic primary sources (Quran or graded hadith collections) and be reviewed by knowledgeable reviewers before merging.
- **Respect across schools of thought:** Keep discussions and copy welcoming across Islamic schools of thought (*madhahib*) and personal remembrance habits.

---

## Reporting Bugs

Please open a [Bug Report](https://github.com/AmrZakiii/dhikr-mac/issues/new?template=bug_report.yml) and include:
- macOS version and Mac architecture (Apple silicon or Intel)
- Dhikr version (or commit hash if built from source)
- Clear steps to reproduce, expected vs. actual behavior
- Relevant state: notification style (Banners vs. Alerts), Focus / Do Not Disturb, Quiet Hours, or Auto-pause settings

If you find a security vulnerability, **do not** open a public issue — please report it privately following [SECURITY.md](SECURITY.md).
