# Dhikr — implementation contract (read before writing any code)

Functional source of truth: `DHIKR_SPEC.md` (§5 scheduling, §7 data, §8 tests). Visual: `DHIKR_Design.pdf`.
This file fixes the module layout, APIs and exact semantics so parallel workers stay consistent.

## Layout and file ownership

```
Dhikr.xcodeproj               lead only (folder-synchronized groups; never edit by hand)
DhikrCore/                    framework target, macOS 14, Foundation + SwiftData only (no SwiftUI/AppKit/UserNotifications)
  Domain/Models.swift         lead only (contract types)
  Domain/PlanMath.swift       worker H1
  Domain/Scheduler.swift      worker H1  (pure batch selection)
  Domain/SessionEngine.swift  worker H1  (pure state machine)
  Persistence/…               worker H2
  Coordinator/…               worker H2
DhikrCoreTests/               XCTest, no host app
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
