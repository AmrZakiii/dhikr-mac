# ذِكْر — Manual QA Checklist

Use this checklist to verify macOS GUI, notification, lifecycle, accessibility, and persistence behaviors that cannot be covered by headless `DhikrCoreTests`.

## Setup

- Build release: `scripts/build-app.sh release` (or install with `zsh scripts/install.sh`).
- For fast timing tests, build debug (`scripts/build-app.sh debug`) and run with `DHIKR_DEMO_SPEED=60 build/Dhikr.app/Contents/MacOS/Dhikr`.
- Inspect store files in `~/Library/Application Support/Dhikr/` (`store.json` for normal runs, `store-demo.json` for demo runs).

---

## 1. First Launch & Onboarding

- [ ] **Fresh first launch**
  - **Steps:** Quit Dhikr. Remove or move `~/Library/Application Support/Dhikr/store.json` and reset `onboardingComplete` (`defaults delete app.dhikr.mac dhikr.settings.onboardingComplete`). Launch `Dhikr.app`.
  - **Expected:** No Dock icon appears (`LSUIElement`). Menu-bar bead icon appears. Onboarding window opens in Arabic (RTL) by default, showing the `ذِكْر` wordmark, privacy statement, language toggle (Arabic/English), opt-in Launch at Login (off by default), phrase/target selection with schedule preview, and contextual notification permission step. No reminders are scheduled until you explicitly start a session.

## 2. Notification Permission (Allow / Deny / Revoke)

- [ ] **Allow permission**
  - **Steps:** Click Allow when prompted during onboarding or Settings.
  - **Expected:** Permission status updates to authorized; starting a session schedules native notifications normally.
- [ ] **Deny permission**
  - **Steps:** Deny notifications when prompted (or disable in **System Settings → Notifications → Dhikr** before starting).
  - **Expected:** Menu-bar icon shows the warning badge (`!`), popover and Settings display a clear denied status with a button to open System Settings. Automatic reminders do not schedule; manual counting and plan editing remain usable. No unsolicited floating window bypasses denial.
- [ ] **Revoke permission mid-session**
  - **Steps:** Start an active session, then turn off notifications for Dhikr in System Settings and return to the app.
  - **Expected:** Active session pauses with `permissionDenied`, pending notification is canceled, and status is surfaced. Re-enabling notifications in System Settings does **not** auto-resume; you must click Resume explicitly.

## 3. Starting a Session & Schedule Preview

- [ ] **Start session with seed plan**
  - **Steps:** Open Plan editor, verify default 7 seed phrases (total 600), 8 h duration, batch size 10, Smart Mix. Check preview (60 batches, 8 min interval). Click Start.
  - **Expected:** Session enters `active` state. Initial reminder is due at `start + 8 min` (not immediately). Popover displays progress ring `0/600`, next phrase, and countdown.
- [ ] **Short cadence warning**
  - **Steps:** Configure a plan whose interval is `< 2 min` (e.g., 100 total, 10 min, batch 1 → 6 s or batch 5 → 30 s).
  - **Expected:** Preview warns that reminders are frequent. Intervals `< 15 s` are rejected; intervals `15–119 s` require explicit acceptance before starting.

## 4. Reminder Banner & Notification Actions

- [ ] **Native reminder delivery with Done / Snooze**
  - **Steps:** Wait for a reminder to fire (or use demo mode). Expand the macOS notification banner (or set Dhikr's notification style to **Alerts** in System Settings).
  - **Expected:** Title is `ذِكْر`; body shows the exact single phrase and count (e.g., `سُبْحَانَ اللَّهِ` / `ردّد الذكر 10 مرات`). Expanding the banner reveals **Done** (`تم الذكر`) and **Snooze** (`بعد 5 دقائق`, matching Settings).
- [ ] **Confirm via Done action**
  - **Steps:** Click **Done** on the notification.
  - **Expected:** Completed count increases by exactly the batch count, notification is dismissed, and the next single reminder is scheduled.
- [ ] **Snooze via Snooze action**
  - **Steps:** When the next reminder arrives, click **Snooze**.
  - **Expected:** Completed count does **not** change. One replacement reminder is scheduled for `now + snoozeMinutes` (5/15/30 min). No other reminder fires while snoozed.
- [ ] **Dismiss or tap notification**
  - **Steps:** Dismiss a banner (swipe/close) and, on another reminder, click the banner body.
  - **Expected:** Dismissing never counts as completed. Clicking the banner opens the popover/pending card (best-effort) without marking the reminder done.

## 5. Duplicate Done (Idempotency)

- [ ] **Confirm same reminder twice**
  - **Steps:** When a reminder is pending, confirm it rapidly via the popover **Done** button (or Done shortcut) and/or click Done on a stale banner if still visible.
  - **Expected:** Credited exactly once. Progress never double-counts, and no error is shown to the user.

## 6. Popover Pending Card

- [ ] **Confirm, Snooze, and Skip from popover**
  - **Steps:** Let a reminder become due (even if you dismissed the macOS banner). Open the menu-bar popover.
  - **Expected:** A pending reminder card displays the exact pending phrase and count with **Done**, **Snooze**, and **Skip** actions. **Skip** clears the pending batch without crediting progress and schedules the next phrase.

## 7. Manual Counter

- [ ] **Manual count during active session**
  - **Steps:** Open Manual Counter in the popover, select a phrase, enter a count, and click **Log** (`تسجيل`).
  - **Expected:** Session progress increments and caps at the phrase's remaining target.
- [ ] **Overlap with pending reminder**
  - **Steps:** While a reminder is pending for phrase A (count 10, remaining 10), manually log 6 for phrase A.
  - **Expected:** Pending reminder is reissued with reduced count (4) and a new generation ID; logging the remaining 4 cancels the pending reminder and advances to the next phrase without double credit.
- [ ] **Manual count outside a session**
  - **Steps:** With no active session (or after ending a session), log a manual count.
  - **Expected:** Recorded as a standalone event in History without starting a session or altering prior session totals.

## 8. Pause & Resume (Manual)

- [ ] **Manual pause and resume**
  - **Steps:** During an active session, click **Pause**. Wait 2+ minutes. Click **Resume**.
  - **Expected:** While paused, menu-bar icon dims with a pause glyph, any scheduled/delivered reminder is canceled, and remaining active time is frozen. On Resume, the next reminder is scheduled for `now + interval` (no instant catch-up burst).

## 9. Sleep & Wake (Auto-Pause)

- [ ] **System sleep with auto-pause enabled**
  - **Steps:** Ensure **Auto-pause on sleep/inactivity** is on in Settings. Start an active session, note remaining active time, put the Mac to sleep for 3+ minutes, then wake it.
  - **Expected:** Session pauses automatically during sleep (`sleep` reason) and cancels pending notifications. On wake, active budget reflects time frozen during sleep and scheduling resumes cleanly with no notification burst.
- [ ] **Manual pause preserved across sleep/wake**
  - **Steps:** Manually pause a session, sleep the Mac, then wake it.
  - **Expected:** Session remains paused after wake because the `manual` pause reason is still set.

## 10. Screen Lock & Fast User Switch

- [ ] **Lock screen / inactive user session**
  - **Steps:** With auto-pause enabled and a session active, lock the screen (`⌃⌘Q`) or switch to another macOS user account for 2+ minutes, then unlock/switch back.
  - **Expected:** Session pauses on session resignation (`inactive` reason) and resumes on return without consuming active budget while locked/inactive.

## 11. Quiet Hours

- [ ] **Enter and exit quiet hours**
  - **Steps:** Enable Quiet Hours in Settings and set a window starting 1 minute from now and ending 3 minutes from now (also test a window wrapping midnight, e.g. `22:00–06:00`). Start a session.
  - **Expected:** At quiet-hours start, session pauses (`quietHours`), cancels pending notifications, and freezes active time. At quiet-hours end, session auto-resumes (unless also manually paused) and schedules the next reminder without a burst.

## 12. Quit & Relaunch

- [ ] **Graceful quit**
  - **Steps:** Start an active session, note completed counts and remaining time, then quit Dhikr from the popover or Settings. Relaunch `Dhikr.app`.
  - **Expected:** Pending notification was canceled on quit. On relaunch, session is restored in **Paused** state (`launchRecovery`) with all confirmed counts intact. Clicking **Resume** continues the session cleanly.

## 13. Force Kill (`kill -9`) & Relaunch

- [ ] **Unexpected termination**
  - **Steps:** Start an active session, let it run for ~2 minutes so a heartbeat is recorded, then force-kill it (`kill -9 $(pgrep -x Dhikr)`). Wait 2 minutes and relaunch `Dhikr.app`.
  - **Expected:** Session restores **Paused** (`launchRecovery`), anchored at the last heartbeat (does not assume you were reciting while dead). Orphan notifications are purged. Clicking **Resume** continues cleanly.

## 14. Timezone Change

- [ ] **Change system timezone**
  - **Steps:** Log a few recitations, note their day in History. Change macOS timezone in **System Settings → General → Date & Time** (e.g., across a day boundary) while a session is active or paused.
  - **Expected:** No duplicate reminders or negative elapsed time. Existing events remain attributed to the local date of their recorded `timezoneId`. Daily routine does not fire a second time on the same local date key.

## 15. Daily Routine (Once Per Local Day)

- [ ] **Scheduled routine start**
  - **Steps:** In Settings, enable Daily Routine, choose a preset, and set start time 1–2 minutes from now. Ensure no session is active.
  - **Expected:** At the scheduled time, Dhikr starts a session from the chosen preset once. Quitting and relaunching later the same day does **not** start a second routine session.
- [ ] **Overlap with existing active session**
  - **Steps:** Start a session manually before the routine's scheduled time (on a new local day).
  - **Expected:** Existing session is kept untouched; Dhikr shows a non-intrusive routine offer/notice rather than replacing the active session.

## 16. Launch at Login

- [ ] **Enable and verify approval flow**
  - **Steps:** With `Dhikr.app` installed in `/Applications` or `~/Applications`, toggle **Launch at Login** on in Settings.
  - **Expected:** `SMAppService.mainApp` registers the login item. If macOS reports `.requiresApproval`, Settings displays the approval status and a button opening **System Settings → General → Login Items**. After approving and logging out/in, Dhikr launches automatically in the menu bar without restarting an ended session.

## 17. Language Switch (`ar` / `en`) & RTL / LTR

- [ ] **Runtime switch without relaunch**
  - **Steps:** Open the popover and Main window (Plan, History, Presets, Settings). Toggle language between **العربية** and **English** in Settings.
  - **Expected:** All visible text updates immediately without relaunch. Arabic uses RTL layout with properly shaped diacritics (`ذِكْر`, `سُبْحَانَ اللَّهِ`, etc.); English uses LTR layout. Notification action labels update for newly scheduled reminders.

## 18. Appearance (Light / Dark / System)

- [ ] **Theme switching**
  - **Steps:** Switch Appearance between **System**, **Light**, and **Dark** in Settings (and toggle macOS system appearance while on System).
  - **Expected:** Popover, Onboarding, and Main window update immediately. Text, progress rings, cards, and charts remain legible in both modes (forest green / ivory in light; charcoal / dark card / sage in dark).

## 19. Reduce Motion

- [ ] **macOS Reduce Motion**
  - **Steps:** Enable **System Settings → Accessibility → Display → Reduce motion**. Open popover, switch tabs, start/pause a session, and log counts.
  - **Expected:** Transitions are calm/minimal with no jarring or continuous animations.

## 20. Increase Contrast

- [ ] **macOS Increase Contrast**
  - **Steps:** Enable **System Settings → Accessibility → Display → Increase contrast**. Inspect popover, Plan editor, History, and Settings in both Light and Dark modes.
  - **Expected:** Card borders and dividers become visibly stronger (`DS.cardBorderHighContrast`, 1.5 pt border width) and all labels/buttons remain clearly readable.

## 21. Larger Text

- [ ] **Increased text size**
  - **Steps:** Increase macOS text size (**System Settings → Accessibility → Display → Text size**). Inspect popover, Plan editor (including long Arabic phrases with diacritics), History, Presets, and Settings.
  - **Expected:** Long phrases wrap cleanly without truncation or clipped controls; popover scrolls smoothly when content exceeds height.

## 22. Multi-Display Menu Bar

- [ ] **External / secondary display**
  - **Steps:** Connect a second display. Click the Dhikr menu-bar icon on both the primary and secondary displays.
  - **Expected:** The popover opens anchored cleanly to the clicked display's menu bar, stays within screen bounds, and opening Settings/Main window brings the window to the front.

## 23. Silent Mode

- [ ] **Silent notifications**
  - **Steps:** Enable **Silent notifications** in Settings. Trigger a reminder (or test notification).
  - **Expected:** Notification banner appears without playing a sound. Disabling Silent mode restores the default notification sound.

## 24. Focus / Do Not Disturb Mode

- [ ] **Active Focus mode**
  - **Steps:** Enable **Do Not Disturb** (or another Focus that silences Dhikr) in macOS Control Center while a session is active. Let 1–2 reminder intervals pass, then turn Focus off.
  - **Expected:** macOS suppresses/delivers banners according to Focus settings (Dhikr does not bypass Focus). Any expired pending reminders are not credited; remaining batches are redistributed at normal intervals (≥ 2 min floor) with no catch-up storm.

## 25. Test Notification

- [ ] **Send test notification**
  - **Steps:** Note current session count and History totals. Click **Send test notification** in Settings.
  - **Expected:** A notification clearly marked as a test arrives. Clicking or dismissing it does **not** increment any session target, today's total, or lifetime count.

## 26. Reset Data Confirmation

- [ ] **Destructive reset**
  - **Steps:** In Settings, click **Reset all data**. Cancel the confirmation dialog first; verify nothing was deleted. Click **Reset all data** again and confirm.
  - **Expected:** Active session (if any) is cleared, all session history and standalone events are deleted (History shows zeros/empty states), while phrases and presets remain intact.

## 27. History Ledger Accuracy

- [ ] **Totals equal confirmed events**
  - **Steps:** Complete a mix of notification Done confirmations, in-session manual logs, and standalone manual logs; also skip/snooze/dismiss a few reminders. Inspect History (Today, 7-day chart, Lifetime, and per-phrase progress).
  - **Expected:** Today, 7-day sum, and Lifetime match the exact sum of confirmed/manual `CompletionEvent` counts in `store.json`. Skipped, snoozed, dismissed, and expired reminders add `0`. Empty days show `0` cleanly.

## 28. Demo Mode Isolation

- [ ] **Demo clock does not touch production store**
  - **Steps:** Record the timestamp and contents of `~/Library/Application Support/Dhikr/store.json`. Build debug (`scripts/build-app.sh debug`) and run `DHIKR_DEMO_SPEED=60 build/Dhikr.app/Contents/MacOS/Dhikr`. Start a session, confirm a reminder, and quit.
  - **Expected:** Accelerated session writes only to `~/Library/Application Support/Dhikr/store-demo.json`. Production `store.json` is completely unmodified.
