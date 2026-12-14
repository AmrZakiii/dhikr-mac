# ذِكْر — Dhikr for Mac v1.1.0

## New
- **Persistent reminder popup.** When a reminder is due, a small card drops down from the menu-bar icon and stays on screen until you choose **Done**, **Snooze** or **Skip**. It works across Spaces and full-screen apps, never steals keyboard focus from the app you're using, and is announced to VoiceOver. It's on by default; turn it off in Settings → Reminders.
- Promo videos (Arabic and English) attached to this release, rendered from the app's real SwiftUI views.

## Fixed
- **App froze when changing Settings → Menu bar display** (icon only / progress / countdown). The menu-bar label is now a single cached image, which ends a layout feedback loop that pinned the CPU at 100%.
- The menu-bar progress ring now shows even very small progress.
- Double-clicking a reminder button can no longer act on the following reminder.

## Upgrade
Quit Dhikr, replace `Dhikr.app` with the one from `Dhikr-1.1.0.zip`, and open it again. Your sessions, history and settings are kept.
