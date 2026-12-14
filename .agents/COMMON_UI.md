COMMON RULES FOR ALL APP/UI WORKERS (Dhikr for Mac — native macOS 14+ menu-bar app, Swift 5 mode, SwiftUI + AppKit, single module "Dhikr"):
- READ FIRST fully: docs/CONTRACT.md (all of it, esp. "App layer" and "Additions"), DHIKR_SPEC.md (§1–4, §8), CLAUDE_CODE_START.md,
  Dhikr/DesignSystem/*.swift (use DS colors/fonts/components — don't reinvent), Dhikr/App/AppEnvironment.swift,
  Dhikr/Services/*.swift (scaffold API), DhikrCore/Coordinator/SessionCoordinator.swift + Protocols.swift + HistoryStats.swift,
  DhikrCore/Domain/Models.swift, PlanMath.swift, SessionEngine.swift (public API). Visual reference: DHIKR_Design.pdf pages 3–7
  (you may read the PDF). Don't modify DhikrCore or DesignSystem (report needed changes instead).
- Arabic-first: default language ar, RTL. EVERY visible string via `L10n.t("key", "<YourTable>")` with BOTH ar and en entries in
  your own `Dhikr/Resources/ar.lproj/<Table>.strings` and `en.lproj/<Table>.strings` (format: "key" = "value"; UTF-8; escape quotes).
  Arabic copy must be natural, calm, respectful; exact app name ذِكْر. Never claim counts are Sunnah; presets are "personal templates".
  Keep Western digits; never manually reverse numbers. Use `.monospacedDigit()` for counters.
- Native & accessible: real Buttons/Toggles/Pickers, `.accessibilityLabel`/`.accessibilityValue` where meaning isn't textual,
  keyboard reachable, respect Reduce Motion (DS components already do), no tiny gold text, wrap long Arabic phrases
  (`.fixedSize(horizontal: false, vertical: true)`, `.multilineTextAlignment`), no clipped text at larger sizes.
- No inert controls, no fake data outside `#if SNAPSHOT` fixtures. All state comes from env/coordinator/repository.
- Verify: `./scripts/typecheck-ui.sh` must print TYPECHECK OK (other workers edit other folders concurrently — if an error is
  only in someone else's file, wait a minute and retry; never edit their files). Then `./scripts/build-app.sh debug` must
  succeed. Then render your snapshots with `./scripts/snapshot.sh <filter>` and LOOK at the PNGs (read the image files) in
  ar-light, ar-dark, en-light, en-dark; fix layout/RTL/contrast/clipping issues you see. Iterate until polished.
- Shell: run each command alone, exactly one of: ./scripts/typecheck-ui.sh, ./scripts/build-app.sh debug, ./scripts/snapshot.sh <filter>,
  ./scripts/run-tests.sh, ls, cat, grep, head, tail, wc, find, mkdir, pwd, echo, sed -n, diff, plutil -lint <file>. NO pipes, &&, cd,
  redirection or other programs (a denied command aborts your whole run). Do not run git.
- FINAL REPORT: files created/changed, verification results, snapshot names you registered, anything you need from other owners.
