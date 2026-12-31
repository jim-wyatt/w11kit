#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
# Fast syntax gate for the kit (WSL; seconds, no admin, changes nothing). Run it
# before every commit.
#   *.ps1        Windows PowerShell 5.1's own parser (powershell.exe, one call), then
#                dev/Test-KitUpdate.ps1 (the updater against real signed tags) and
#                dev/Test-KitFirstRun.ps1 (the first build's questions and checklist)
#                dev/Test-KitCommon.ps1 (the passwords' certificates)
#   *.py         python3 -m py_compile (bytecode into a temp dir, not the repo)
#   *.sh         bash -n; shellcheck too if installed (warnings shown, not fatal)
#   linters      if installed (warnings shown, not fatal; the lint workflow runs them pinned,
#                and there a finding fails): zizmor and actionlint on .github/, Bandit
#                on the Python (dev/bandit.yaml)
#   config/*.json, config/baselines/**.json (the baseline pins), private/*.json (when the
#                folder is there)  must parse
#   profiles/*/profile.json  dev/Test-Profiles.ps1 (KitProfile.ps1's own Test-KitProfile, through
#                powershell.exe, and a case per rule)
#   *.md         dev/Test-DocLinks.py: every relative link and #anchor resolves
# Files: tracked plus new untracked ones (not ignored); in a folder that is not a git
# checkout (the public export's tree), every file under it. Exit 0 only if no errors.
# W11KIT_SKIP_PS=1        skips the PowerShell parse, the updater and first-run tests and the
#                         profile check (CI's Linux job; the Windows job runs them all).
# W11KIT_SKIP_DOCLINKS=1  skips the link check (dev/Export-Public.sh runs it as its own check).
set -uo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
cd "$REPO" || exit 1
TMP=$(mktemp -d)
trap 'rm -rf -- "$TMP"' EXIT

if [[ $(git rev-parse --show-toplevel 2>/dev/null) == "$REPO" ]]; then
    mapfile -d '' FILES < <(git ls-files -z --cached --others --exclude-standard)
else   # not a checkout of its own
    mapfile -d '' FILES < <(find . \( -name .git -o -path ./work \) -prune -o -type f -printf '%P\0')
fi
pick() {   # pick <extension>: existing files with that extension
    local f
    for f in "${FILES[@]}"; do [[ $f == *."$1" && -f $f ]] && printf '%s\n' "$f"; done | sort -u
}
mapfile -t PS < <(pick ps1)
mapfile -t PY < <(pick py)
mapfile -t SH < <(pick sh)
JSON=()
for f in config/*.json config/baselines/*.json config/baselines/*/*.json private/*.json; do
    [[ -f $f ]] && JSON+=("$f")
done
errors=0 warnings=0
fail() { echo "$*"; errors=$((errors + 1)); }

# --- PowerShell 5.1 parser ------------------------------------------------------------
if (( ${#PS[@]} )) && [[ ${W11KIT_SKIP_PS:-} == 1 ]]; then
    echo "PowerShell parse skipped (W11KIT_SKIP_PS=1): ${#PS[@]} files"
elif (( ${#PS[@]} )); then
    pwsh51=$(command -v powershell.exe || echo /mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe)
    if [[ ! -x $pwsh51 ]]; then
        fail 'powershell.exe not found (WSL interop off?): PowerShell files not checked'
    else
        # One call for all files: a list of 'repo path|UNC path' lines, read by the parser script
        list=''
        for f in "${PS[@]}"; do list+="'${f//\'/\'\'}|$(wslpath -w "$REPO/$f" | sed "s/'/''/g")',"; done
        ps_script="\$n = 0
foreach (\$pair in @(${list%,})) {
    \$rel, \$path = \$pair -split '\\|', 2
    \$tokens = \$null; \$errs = \$null
    try {
        [void][System.Management.Automation.Language.Parser]::ParseFile(\$path, [ref]\$tokens, [ref]\$errs)
    } catch { \"\${rel}:0: cannot read: \$(\$_.Exception.Message)\"; \$n++; continue }
    foreach (\$e in \$errs) { \"\${rel}:\$(\$e.Extent.StartLineNumber): \$(\$e.Message)\"; \$n++ }
}
exit [Math]::Min(\$n, 255)"
        enc=$(printf '%s' "$ps_script" | iconv -f utf-8 -t utf-16le | base64 -w0)
        out=$(cd /mnt/c && "$pwsh51" -NoProfile -NonInteractive -EncodedCommand "$enc" 2>&1 | tr -d '\r')
        rc=$?   # pipefail: powershell.exe's exit code = number of errors (capped at 255)
        [[ -n $out ]] && echo "$out"
        (( rc )) && errors=$((errors + rc))
        # The updater against real signed tags (dev/Test-KitUpdate.ps1, a few seconds)
        if [[ -f dev/Test-KitUpdate.ps1 && -f scripts/KitUpdate.ps1 ]]; then
            t=$(wslpath -w "$REPO/dev/Test-KitUpdate.ps1" | sed "s/'/''/g"); k=$(wslpath -w "$REPO" | sed "s/'/''/g")
            enc=$(printf '%s' "\$ProgressPreference = 'SilentlyContinue'; & ([scriptblock]::Create([IO.File]::ReadAllText('$t'))) -KitRoot '$k'; exit \$LASTEXITCODE" | iconv -f utf-8 -t utf-16le | base64 -w0)
            out=$(cd /mnt/c && "$pwsh51" -NoProfile -NonInteractive -EncodedCommand "$enc" 2>&1 | tr -d '\r')
            rc=$?
            if (( rc )); then echo "$out"; fail 'updater test: dev/Test-KitUpdate.ps1 failed'
            else echo "updater test: $(grep -c '^PASS' <<<"$out") checks passed (dev/Test-KitUpdate.ps1)"; fi
        fi
        # The first build's questions and checklist (dev/Test-KitFirstRun.ps1)
        t=$(wslpath -w "$REPO/dev/Test-KitFirstRun.ps1" | sed "s/'/''/g"); k=$(wslpath -w "$REPO" | sed "s/'/''/g")
        enc=$(printf '%s' "\$ProgressPreference = 'SilentlyContinue'; & ([scriptblock]::Create([IO.File]::ReadAllText('$t'))) -KitRoot '$k'; exit \$LASTEXITCODE" | iconv -f utf-8 -t utf-16le | base64 -w0)
        out=$(cd /mnt/c && "$pwsh51" -NoProfile -NonInteractive -EncodedCommand "$enc" 2>&1 | tr -d '\r')
        rc=$?
        if (( rc )); then echo "$out"; fail 'first-run test: dev/Test-KitFirstRun.ps1 failed'
        else echo "first-run test: $(grep -c '^PASS' <<<"$out") checks passed (dev/Test-KitFirstRun.ps1)"; fi
        # The shared helpers (dev/Test-KitCommon.ps1)
        t=$(wslpath -w "$REPO/dev/Test-KitCommon.ps1" | sed "s/'/''/g"); k=$(wslpath -w "$REPO" | sed "s/'/''/g")
        enc=$(printf '%s' "\$ProgressPreference = 'SilentlyContinue'; & ([scriptblock]::Create([IO.File]::ReadAllText('$t'))) -KitRoot '$k'; exit \$LASTEXITCODE" | iconv -f utf-8 -t utf-16le | base64 -w0)
        out=$(cd /mnt/c && "$pwsh51" -NoProfile -NonInteractive -EncodedCommand "$enc" 2>&1 | tr -d '\r')
        rc=$?
        if (( rc )); then echo "$out"; fail 'shared-helper test: dev/Test-KitCommon.ps1 failed'
        else echo "shared-helper test: $(grep -c '^PASS' <<<"$out") checks passed (dev/Test-KitCommon.ps1)"; fi
        # The hardware profiles, with the build's own Test-KitProfile (dev/Test-Profiles.ps1)
        t=$(wslpath -w "$REPO/dev/Test-Profiles.ps1" | sed "s/'/''/g"); k=$(wslpath -w "$REPO" | sed "s/'/''/g")
        enc=$(printf '%s' "\$ProgressPreference = 'SilentlyContinue'; & ([scriptblock]::Create([IO.File]::ReadAllText('$t'))) -KitRoot '$k'; exit \$LASTEXITCODE" | iconv -f utf-8 -t utf-16le | base64 -w0)
        out=$(cd /mnt/c && "$pwsh51" -NoProfile -NonInteractive -EncodedCommand "$enc" 2>&1 | tr -d '\r')
        rc=$?
        out=$(grep -v -e '^PROFILES OK:' -e '^rule cases: .* behave$' <<<"$out")
        [[ -n $out ]] && echo "$out"
        (( rc )) && fail 'profiles: dev/Test-Profiles.ps1 found errors'
    fi
fi

# --- Python ---------------------------------------------------------------------------
for f in "${PY[@]}"; do
    PYTHONPYCACHEPREFIX="$TMP/pycache" python3 -m py_compile "$f" 2>&1 || fail "$f: py_compile failed"
done

# --- Shell ----------------------------------------------------------------------------
for f in "${SH[@]}"; do
    bash -n "$f" || fail "$f: bash -n failed"
done
if (( ${#SH[@]} )) && command -v shellcheck >/dev/null; then
    sc=$(shellcheck -f gcc "${SH[@]}" 2>&1)
    if [[ -n $sc ]]; then
        while IFS= read -r line; do echo "shellcheck (not fatal): $line"; done <<<"$sc"
        warnings=$(grep -c . <<<"$sc")
    fi
fi

# --- Linters: zizmor, actionlint, Bandit (if installed) --------------------------------
lint() {   # lint <name> <command...>: the command's output as warnings
    local out line rc
    out=$("${@:2}" 2>&1); rc=$?
    (( rc )) || return 0
    [[ -n $out ]] || out="exit code $rc"
    while IFS= read -r line; do echo "$1 (not fatal): $line"; done <<<"$out"
    warnings=$((warnings + 1))
}
if [[ -d .github/workflows ]]; then
    command -v zizmor >/dev/null && lint zizmor zizmor --offline --quiet .github
    command -v actionlint >/dev/null && lint actionlint actionlint -no-color .github/workflows/*.yml
fi
if (( ${#PY[@]} )) && command -v bandit >/dev/null; then
    lint bandit bandit -q -c dev/bandit.yaml -f custom \
        --msg-template '{relpath}:{line}: {test_id} ({severity}): {msg}' "${PY[@]}"
fi

# --- JSON -----------------------------------------------------------------------------
for f in "${JSON[@]}"; do
    msg=$(python3 -c '
import json, sys
try:
    json.load(open(sys.argv[1], encoding="utf-8-sig"))
except ValueError as e:
    print(e); sys.exit(1)' "$f") || fail "$f: not valid JSON: $msg"
done

# --- Hardware profiles: checked in the PowerShell part above ---------------------------
PROFILES=(profiles/*/profile.json)

# --- Unit tests of the pure Python logic (quiet unless one fails) ------------------------
units=$(PYTHONPYCACHEPREFIX="$TMP/pycache" python3 dev/Test-Units.py 2>&1) || { echo "$units"; fail 'unit tests: dev/Test-Units.py failed'; }

# --- Markdown links -------------------------------------------------------------------
# With the export's exclude list at hand, a public page that links into a private folder
# is an error here already, not only when the export runs.
links=skipped
if [[ ${W11KIT_SKIP_DOCLINKS:-} != 1 ]]; then
    link_args=()
    [[ -f private/public-export.exclude ]] && link_args=(--private-paths private/public-export.exclude)
    out=$(PYTHONPYCACHEPREFIX="$TMP/pycache" python3 dev/Test-DocLinks.py "$REPO" "${link_args[@]}")
    rc=$?
    last=${out##*$'\n'}
    [[ $last =~ ^DOC\ LINKS\ [A-Z]+:\ ([0-9]+) ]] && links=${BASH_REMATCH[1]}
    if (( rc )); then
        echo "$out"
        fail 'docs: dev/Test-DocLinks.py found broken links'
    fi
fi

# --- PSScriptAnalyzer pin ---------------------------------------------------------------
# Every lint workflow calls dev/Invoke-PSScriptAnalyzer.ps1 with their own PSSA_VERSION and
# PSSA_SHA256: the pairs must be the same. (The second workflow is not in the public export.)
other=.for''gejo/workflows/lint.yml
pin() { grep -E "^ +$2:" "$1" 2>/dev/null | head -1 | sed -E "s/^ +$2: *'([^']*)'.*/\1/"; }
if [[ -f .github/workflows/lint.yml && -f $other ]]; then
    for v in PSSA_VERSION PSSA_SHA256; do
        a=$(pin .github/workflows/lint.yml "$v"); b=$(pin "$other" "$v")
        [[ -n $a && $a == "$b" ]] || fail "$v differs between .github/workflows/lint.yml ('$a') and $other ('$b'): keep them equal"
    done
fi

# --- Licence headers ----------------------------------------------------------------------
# Every code file starts with the two SPDX lines (after a shebang, '@echo off' or an XML
# declaration): see CONTRIBUTING.md, "Licence of contributions".
nohdr=()
for f in "${FILES[@]}"; do
    case $f in
        *.ps1|*.py|*.sh|*.cmd|*.xml|.github/*.yml|*/workflows/*.yml) ;;
        *) continue ;;
    esac
    [[ -f $f ]] || continue
    head -n 4 -- "$f" | grep -q 'SPDX-License-Identifier: MIT' || nohdr+=("$f")
done
for f in "${nohdr[@]}"; do fail "$f: no SPDX licence header in its first lines (SPDX-License-Identifier: MIT)"; done

# --- Release placeholders ---------------------------------------------------------------
# The repository URL and the security contact are filled in; none may come back (private/ is
# not published). The patterns are split so that this file doesn't contain them.
ph=$(git -C "$REPO" grep -n -e '<repository'' URL>' -e '<security'' contact>' -e 'OWN''ER/REPO' -- ':!private' ':!dev/Export-Public.sh' 2>/dev/null)
[[ -n $ph ]] && { echo "$ph"; fail 'placeholders: a release placeholder (repository URL, security contact, owner/repo) is back (above)'; }

summary="${#PS[@]} PowerShell, ${#PY[@]} Python, ${#SH[@]} shell, ${#JSON[@]} JSON files, ${#PROFILES[@]} profiles, $links doc links: $errors error(s), $warnings linter warning(s)"
if (( errors )); then echo "SYNTAX FAIL: $summary"; exit 1; fi
echo "SYNTAX OK: $summary"
