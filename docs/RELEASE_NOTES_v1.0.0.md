# ذِكْر — Dhikr for Mac v1.0.0

First public release of **ذِكْر (Dhikr for Mac)** — a calm, Arabic-first, 100% offline native macOS menu-bar companion that gently reminds you to remember Allah throughout your day.

## Highlights

- **Menu-bar companion (`LSUIElement`):** Lives quietly in the macOS menu bar with no Dock icon, progress ring, completed/remaining counts, next phrase and countdown, and configurable menu-bar display (icon only, progress, or countdown).
- **Flexible session plans:** Editable per-phrase targets, seed dhikr suggestions, custom phrases with full Arabic diacritics, live schedule preview, and short-cadence warnings.
- **Three deterministic scheduling modes:** **Smart Mix** (round-robin rotation), **Grouped** (phrase by phrase), and **Single** (one recitation at a time).
- **Native macOS notifications + popover pending card:** `UNUserNotificationCenter` banners with **Done** (`تم الذكر`) and **Snooze** (`5 / 15 / 30 min`) actions, silent mode, single-live-reminder design (no notification queue storms), and an always-reachable popover pending card with local **`⌘↩`** Done shortcut.
- **Manual counter:** Log recitations manually inside a session (adjusting or reissuing overlapping pending reminders to avoid double credit) or standalone outside any session.
- **Pause, quiet hours & crash/quit recovery:** Manual pause/resume, auto-pause on system sleep, display sleep, screen lock, or fast user switch, midnight-wrapping Quiet Hours, and `launchRecovery` that restores unfinished sessions paused with counts intact.
- **History, presets & daily routine:** Today, 7-day, and lifetime totals derived strictly from confirmed completion events, accessible 7-day chart and table, per-phrase progress, editable personal presets, and an opt-in calendar/DST-safe daily routine.
- **Arabic-first (RTL) & English (LTR):** Instant runtime language switching, System / Light / Dark appearance, VoiceOver labels, Increase Contrast borders, Reduce Motion support, and opt-in **Launch at Login**.
- **100% offline & private:** No account, network requests, cloud sync, analytics, telemetry, ads, or third-party runtime dependencies. All data stays locally at `~/Library/Application Support/Dhikr/store.json`.

## Download & Install

- **Requirements:** macOS 14.0+ (universal binary: Apple silicon `arm64` + Intel `x86_64`).
- **Asset:** `Dhikr-1.0.0.zip`

1. Download and unzip **`Dhikr-1.0.0.zip`**.
2. Move **`Dhikr.app`** into `/Applications` (recommended if you plan to enable **Launch at Login**) or `~/Applications`.
3. Launch `Dhikr.app` and allow notifications when prompted during onboarding.

### First-Launch Gatekeeper Note

Because v1.0.0 is **ad-hoc signed and not notarized** with an Apple Developer ID, macOS Gatekeeper may warn on first launch:
- Right-click **`Dhikr.app`** → **Open**, **or**
- Open **System Settings → Privacy & Security → Open Anyway**.

## Known Limitations

- **Ad-hoc signed, not notarized:** Requires the Gatekeeper first-launch step above; **Launch at Login** may also require approval in **System Settings → General → Login Items**.
- **Intel (`x86_64`) slice untested on Intel hardware:** The universal binary includes `x86_64`, but v1.0.0 has not yet been verified on an Intel Mac.
- **Notification action buttons:** macOS shows **Done** and **Snooze** when a notification banner is expanded (or when Dhikr's notification style is set to **Alerts** in System Settings). Any pending reminder is always reachable in the menu-bar popover.
- **Focus / Do Not Disturb:** System Focus may suppress or delay notification delivery; macOS provides no public API to observe arbitrary Focus states, so the active timer does not pause for Focus and missed reminders rebalance without catch-up bursts.
- **JSON persistence:** Uses an atomic local JSON store (`JSONFileRepository`) rather than SwiftData.

## Checksum

SHA-256: see release asset
