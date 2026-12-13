#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Writes the test evidence of one passed VM test, for a release's assets:

    python3 dev/Get-ReleaseEvidence.py <results folder> --release 0.1.1-beta [--commit <sha>] [--out <file>]

<results folder> holds one test's RESULT and vmtest.log (a CI run's C:\\W11Kit\\work\\ci\\<run>,
or the files of a test by hand); the build manifest is found next to the ISO named in RESULT,
or in the results folder under that ISO's name (a test cycle keeps it there), or passed with
--manifest. The output is Markdown: the result, the Windows build, the update
files, the security baselines (with their SHA-256), the image checks and the VM test's own
summary, as Test-IsoInHyperV.ps1 printed it.

Refused: a test that did not pass, and a test of any commit but the one being released (the
manifest's kitRevision against --commit, by default the commit this kit folder is on).

Only fields on an allow-list are copied. The manifest also holds what is never published (the
renamed built-in accounts, the account names, the computer name, local paths, the commit): the
output is refused if any of them, any local or network path, or a line of the export's
deny-list (private/export-denylist.txt, when the folder is there) appears in it.
docs/dev/MAINTAINING.md, "Publishing a release".
"""
import argparse
import json
import os
import re
import subprocess
import sys

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def wsl_path(p):
    """C:\\X\\y -> /mnt/c/X/y when run in WSL and the Windows path is not readable as given."""
    m = re.match(r'^([A-Za-z]):[\\/](.*)$', p)
    if m and not os.path.exists(p):
        return '/mnt/%s/%s' % (m.group(1).lower(), m.group(2).replace('\\', '/'))
    return p


def read_text(path):
    """vmtest.log is UTF-16 (Windows PowerShell's Tee/Out-File); RESULT is UTF-8 or ANSI."""
    raw = open(path, 'rb').read()
    if raw[:2] in (b'\xff\xfe', b'\xfe\xff'):
        text = raw.decode('utf-16')
    else:
        text = raw.decode('utf-8-sig', errors='replace')
    return text.replace('\r\n', '\n').replace('\r', '\n')


def vm_summary(log):
    """The VM test's summary block, from its header to the line before the Setup errors."""
    lines = log.split('\n')
    start = next((i for i, l in enumerate(lines) if 'VM TEST SUMMARY' in l), None)
    if start is None:
        raise ValueError('vmtest.log has no VM TEST SUMMARY')
    out = []
    for l in lines[start:]:
        if l.startswith('Windows Setup errors') or l.startswith('All files:'):
            break
        out.append(l.rstrip())
    while out and not out[-1]:
        out.pop()
    return out


def secrets_of(manifest):
    """What the evidence must never contain, from the manifest's own data."""
    found = set()
    s = manifest.get('settings') or {}
    acc = s.get('accounts') or {}
    for k, v in acc.items():
        for x in (v if isinstance(v, list) else [v]):
            if isinstance(x, str):
                found.add(x)
    for v in (manifest.get('builtinAccounts') or {}).values():
        for x in (v if isinstance(v, list) else [v]):
            if isinstance(x, str):
                found.add(x)
    cn = s.get('computerName') or (manifest.get('computerName') or {}).get('name')
    if isinstance(cn, str):
        found.add(cn)
    h = kit_hash(manifest)
    if h:
        found.add(h)
    # A computer name that is the profile's id (profile test-pc, PC TEST-PC) is already public
    prof = str(manifest.get('profile', '')).lower()
    return {x for x in found if x and x.lower() != prof}


def kit_hash(manifest):
    """The commit in kitRevision ('build-... (git 0123abc)'), or None."""
    m = re.search(r'\bgit ([0-9a-f]{7,40})\b', str(manifest.get('kitRevision', '')))
    return m.group(1) if m else None


# A path says who and where (user folders, the CI runner's folders, a server): none at all
LEAKS = [re.compile(r'(?<![A-Za-z])[A-Za-z]:[\\/]'), re.compile(r'\\\\[A-Za-z0-9]'),
         re.compile(r'/mnt/[a-z]/'), re.compile(r'/home/')]


def denied(text, deny_file, allow_file=None):
    """The deny-list lines (grep -E, case-insensitive unless CASE:) the text matches, the
    allow-list's exact strings cut first: the same rules as dev/Export-Public.sh."""
    if not deny_file or not os.path.exists(deny_file):
        return []
    allow = []
    if allow_file and os.path.exists(allow_file):
        with open(allow_file, encoding='utf-8') as f:
            allow = [l.rstrip('\r\n') for l in f if l.strip() and not l.startswith('#')]
    for a in allow:
        text = text.replace(a, '')
    hits = []
    with open(deny_file, encoding='utf-8') as f:
        lines = f.read().split('\n')
    for n, line in enumerate(lines, 1):
        line = line.rstrip('\r\n')
        if not line.strip() or line.startswith('#'):
            continue
        opt, pat = ['-i'], line
        if line.startswith('CASE:'):
            opt, pat = [], line[5:]
        r = subprocess.run(['grep', '-q', '-E'] + opt + ['-e', pat], input=text, text=True)
        if r.returncode == 0:
            hits.append('deny-list line %d' % n)   # the number, never the pattern
    return hits


def check(text, secrets, deny_file=None, allow_file=None):
    """The problems that stop the evidence from being written (empty: none)."""
    problems = ['contains a path (%s)' % m.group(0) for p in LEAKS for m in [p.search(text)] if m]
    problems += ['contains a private value of the manifest (%d characters)' % len(x)
                 for x in sorted(secrets)
                 if re.search(r'(?<![A-Za-z0-9])%s(?![A-Za-z0-9])' % re.escape(x), text, re.I)]
    problems += ['matches %s' % d for d in denied(text, deny_file, allow_file)]
    return problems


def check_commit(manifest, commit):
    """The test must be of the commit being released (empty: it is)."""
    h = kit_hash(manifest)
    if not h:
        return 'the manifest names no commit (kitRevision %r)' % manifest.get('kitRevision')
    if not commit or not commit.lower().startswith(h.lower()):
        return 'the test is of commit %s, not of %s, the commit being released' % (h, (commit or '?')[:12])
    return ''


def evidence(release, result, log, manifest):
    passed = [l for l in result.split('\n') if l.startswith('RESULT:')]
    if passed != ['RESULT: PASS']:
        raise ValueError('RESULT says %s, not one RESULT: PASS' % (passed or 'nothing'))
    profile = manifest.get('profile', '?')
    finished = next((l.split(' ', 1)[1] for l in result.split('\n') if l.startswith('finished ')), '?')
    md = ['# W11Kit %s: VM test evidence, profile `%s`' % (release, profile), '',
          'A build of the kit and its unattended install in a Hyper-V VM (Secure Boot, TPM), graded',
          'against `config/vm-expected.json`. How the test works: docs/dev/TESTING.md.', '',
          '| | |', '|---|---|',
          '| Result | **RESULT: PASS** |',
          '| Profile | `%s` (%s) |' % (profile, manifest.get('profileName', '')),
          '| Windows build | %s |' % manifest.get('builtVersion', '?'),
          '| Base image | %s |' % manifest.get('baseImage', '?'),
          '| Source ISO SHA-256 | `%s` |' % manifest.get('sourceIsoSha256', '?'),
          '| ISO boot manager | %s |' % manifest.get('bootManagerVersion', '?'),
          '| Built | %s |' % str(manifest.get('built', '?'))[:10],
          '| Tested | %s |' % finished[:10], '',
          '## Update files', '']
    md += ['- `%s`' % u for u in manifest.get('updates', [])]
    md += ['', '## Security baselines', '']
    md += ['- %s' % b for b in manifest.get('securityBaselines', [])]
    md += ['', '## Image checks', '',
           '- DISM read-back of the image: %s' % re.sub(r'\s*\(.*\)$', '', manifest.get('verification', '?')),
           '- Boot media check: %s' % re.sub(r'\s*\(.*\)$', '', manifest.get('bootVerification', '?')),
           '', '## The VM test summary', '',
           'As `scripts/Test-IsoInHyperV.ps1` printed it (long lines are cut there).', '', '```']
    md += [l for l in vm_summary(log) if not l.startswith('PostInstall finished:')]
    md += ['```', '', 'RESULT: PASS', '']
    return '\n'.join(md)


def find_manifest(results, result):
    """The build manifest of the ISO that RESULT names: the published copy first (a passed ISO is
    moved), then the built one, then that ISO's manifest in the results folder (a test cycle
    deletes its ISO and keeps the manifest there). None when there is none."""
    lines = result.split('\n')
    iso = [l.split(' ', 1)[1].strip() for w in ('published ', 'built ') for l in lines if l.startswith(w)]
    for m in (wsl_path(i + '.manifest.json') for i in iso):
        if os.path.exists(m):
            return m
    for i in iso:
        m = os.path.join(results, i.replace('\\', '/').rsplit('/', 1)[-1] + '.manifest.json')
        if os.path.exists(m):
            return m
    return None


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('results')
    ap.add_argument('--release', required=True, help='the release version, e.g. 0.1.1-beta')
    ap.add_argument('--manifest', help='the build manifest (default: next to the ISO in RESULT, else that ISO\'s manifest in the results folder)')
    ap.add_argument('--commit', help='the commit being released (default: this kit folder\'s HEAD)')
    ap.add_argument('--out', help='output file (default: evidence-<profile>.md here)')
    a = ap.parse_args()
    result = read_text(os.path.join(a.results, 'RESULT'))
    log = read_text(os.path.join(a.results, 'vmtest.log'))
    mpath = a.manifest or find_manifest(a.results, result)
    if not mpath:
        sys.exit('No build manifest next to the ISO that RESULT names, or in the results folder: pass --manifest')
    with open(mpath, encoding='utf-8-sig') as f:
        manifest = json.load(f)
    commit = a.commit
    if not commit:   # Bandit B607 (git from PATH): a maintainer's PC
        r = subprocess.run(['git', '-C', KIT, 'rev-parse', 'HEAD'], capture_output=True, text=True)  # nosec B607
        commit = r.stdout.strip() if r.returncode == 0 else ''
    wrong = check_commit(manifest, commit)
    if wrong:
        sys.exit('EVIDENCE REFUSED: %s' % wrong)
    try:
        text = evidence(a.release, result, log, manifest)
    except ValueError as e:
        sys.exit('EVIDENCE REFUSED: %s' % e)
    problems = check(text, secrets_of(manifest), os.path.join(KIT, 'private', 'export-denylist.txt'),
                     os.path.join(KIT, 'private', 'export-allow.txt'))
    if problems:
        sys.exit('EVIDENCE REFUSED: ' + '; '.join(problems))
    out = a.out or 'evidence-%s.md' % manifest.get('profile', 'unknown')
    with open(out, 'w', encoding='utf-8', newline='\n') as f:
        f.write(text)
    print('EVIDENCE OK: %s (%d lines)' % (out, text.count('\n')))


if __name__ == '__main__':
    main()
