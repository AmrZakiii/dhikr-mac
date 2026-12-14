## Summary

<!-- Briefly describe what this PR changes and why. -->

Fixes #<!-- issue number if applicable -->

## Type of Change

- [ ] Bug fix
- [ ] New feature / enhancement
- [ ] Localization / translation
- [ ] Accessibility improvement
- [ ] Tests / documentation / refactoring

## Screenshots (for UI changes)

<!-- Include Arabic (RTL) and English (LTR) screenshots in Light and Dark modes where relevant (see `zsh scripts/snapshot.sh`). -->

## Verification Checklist

- [ ] `zsh scripts/run-tests.sh` passes with 0 failures (and new tests cover any scheduler, coordinator, or persistence changes)
- [ ] `zsh scripts/check-strings.sh` passes (`STRINGS OK` — all UI strings go through `L10n` with matching `ar` and `en` keys)
- [ ] `zsh scripts/snapshot.sh` reviewed across `ar` (RTL) / `en` (LTR) in both Light and Dark modes (if UI changed)
- [ ] `DHIKR_ARCHS=arm64 zsh scripts/build-app.sh release` builds cleanly
- [ ] `DhikrCore` remains Foundation-only and pure (no UI/system imports)
- [ ] No network calls, telemetry, analytics, private APIs, or third-party runtime dependencies added
- [ ] Religious-content guidelines respected (no claims of Sunnah/obligation for suggested targets; authentic sources cited if adding curated adhkar)
