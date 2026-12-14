#!/bin/zsh
# Verifies every .strings table has identical keys in ar and en, lints them, and that every literal
# L10n.t("key", "Table") used in code exists in that table.
cd "$(dirname "$0")/.."
python3 - <<'PY'
import re, glob, os, sys, subprocess
def keys(path):
    txt = open(path, encoding='utf-8').read()
    return set(re.findall(r'^\s*"((?:[^"\\]|\\.)*)"\s*=', txt, re.M))
bad = 0
tables = {}
for p in sorted(glob.glob('Dhikr/Resources/en.lproj/*.strings')):
    t = os.path.basename(p)[:-8]
    ar = f'Dhikr/Resources/ar.lproj/{t}.strings'
    for f in (p, ar):
        r = subprocess.run(['plutil', '-lint', f], capture_output=True, text=True)
        if r.returncode: print('LINT FAIL', f, r.stdout.strip()); bad += 1
    ke, ka = keys(p), keys(ar) if os.path.exists(ar) else set()
    tables[t] = ke | ka
    for k in sorted(ke - ka): print(f'{t}: missing in ar: {k}'); bad += 1
    for k in sorted(ka - ke): print(f'{t}: missing in en: {k}'); bad += 1
for f in glob.glob('Dhikr/**/*.swift', recursive=True):
    src = open(f, encoding='utf-8').read()
    for m in re.finditer(r'L10n\.t\(\s*"([^"\\]+)"\s*(?:,\s*"([A-Za-z]+)")?', src):
        k, t = m.group(1), m.group(2) or 'Common'
        if '\\(' in k: continue
        if k not in tables.get(t, set()):
            print(f'{f}: key "{k}" not in table {t}'); bad += 1
print('STRINGS OK' if bad == 0 else f'STRINGS: {bad} problem(s)')
sys.exit(1 if bad else 0)
PY
