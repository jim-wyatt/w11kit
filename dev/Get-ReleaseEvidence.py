#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Writes the test evidence of one passed VM test, for a release's assets:

    python3 dev/Get-ReleaseEvidence.py <results folder> [--release 0.1.1-beta] [--commit <sha>] [--out <file>]

Without --release the file says "no version yet" and names the image-input hash: that is what a
CI run writes after a pass (the version isn't known then); a release may attach it as it is, or
the maintainer runs this again with --release to put the version in the title.

<results folder> holds one test's RESULT and vmtest.log (a CI run's C:\\W11Kit\\work\\ci\\<run>,
or the files of a test by hand); the build manifest is found next to the ISO named in RESULT,
or in the results folder under that ISO's name (a test cycle keeps it there), or passed with
--manifest. The output is Markdown: the result, the Windows build, the update
files, the security baselines (with their SHA-256), the image checks and the VM test's own
summary, as Test-IsoInHyperV.ps1 printed it.

Refused: a test that did not pass, and a test of a commit whose image inputs differ from the
release commit's. Image inputs: config, payload, profiles, scripts and the launchers (launchers/, *.cmd);
their hash (--image-hash, below) is the same for any two commits that changed only docs, dev
tools, CI files or the like, so a test stays valid across them. The tested commit is the
manifest's kitRevision; a build with no commit in it is refused. The release commit is --commit,
by default the commit this kit folder is on.

    python3 dev/Get-ReleaseEvidence.py --image-hash <commit> [--repo <folder>]

prints the image-input hash of a commit (also used by dev/Publish-Next.sh).

Only fields on an allow-list are copied. The manifest also holds what is never published (the
renamed built-in accounts, the account names, the computer name, local paths, the commit): the
output is refused if any of them, any local or network path, or a line of the export's
deny-list (private/export-denylist.txt, when the folder is there) appears in it.
docs/dev/MAINTAINING.md, "Publishing a release".
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


IMAGE_DIRS = ('config', 'payload', 'profiles', 'scripts')


def git(repo, *args):
    """Output of a git command in repo; ValueError when git fails."""
    r = subprocess.run(['git', '-C', repo] + list(args), capture_output=True, text=True)  # nosec B607
    if r.returncode != 0:
        raise ValueError('git %s failed: %s' % (' '.join(args[:2]), r.stderr.strip()))
    return r.stdout


def image_lines(commit, repo=KIT):
    """The text the image-input hash is made of: '<git object id> <path>' per line, for the
    trees config, payload, profiles, scripts and launchers (a commit before that folder has
    none), and every top-level *.cmd file, sorted by path."""
    top = git(repo, 'ls-tree', commit).splitlines()   # '<mode> <type> <oid>\t<name>'
    found = {}
    for l in top:
        meta, name = l.split('\t', 1)
        oid = meta.split()[2]
        if name in IMAGE_DIRS or name == 'launchers' or name.endswith('.cmd'):
            found[name] = oid
    missing = [d for d in IMAGE_DIRS if d not in found]
    if missing:
        raise ValueError('commit %s has no %s' % (commit[:12], ', '.join(missing)))
    return ''.join('%s %s\n' % (found[n], n) for n in sorted(found))


# The recompute recipe, for the evidence file and the docs (<tag> is the release tag)
RECIPE = ("for p in config payload profiles scripts $(git ls-tree --name-only <tag> | grep -e '^launchers$' -e '[.]cmd$'); "
          "do echo \"$(git rev-parse <tag>:$p) $p\"; done | LC_ALL=C sort -k2,2 | sha256sum")


def image_hash(commit, repo=KIT):
    """SHA-256 of image_lines(commit); RECIPE recomputes it with plain git."""
    return hashlib.sha256(image_lines(commit, repo).encode('utf-8')).hexdigest()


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
    """The commit in kitRevision, exactly as Build-Iso.ps1 forms it ('build-<stamp> (git 0123abc)'),
    or None: any other suffix (a dirty marker, say) or no commit is not a known commit."""
    m = re.fullmatch(r'build-\S+ \(git ([0-9a-f]{7,40})\)', str(manifest.get('kitRevision', '')))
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
    have_grep = shutil.which('grep') is not None   # the build PC (Windows) has none on its PATH
    for n, line in enumerate(lines, 1):
        line = line.rstrip('\r\n')
        if not line.strip() or line.startswith('#'):
            continue
        opt, pat = ['-i'], line
        if line.startswith('CASE:'):
            opt, pat = [], line[5:]
        if have_grep:
            hit = subprocess.run(['grep', '-q', '-E'] + opt + ['-e', pat], input=text, text=True).returncode == 0  # nosec B603 B607
        else:
            # Python's re for grep -E, line by line like grep. A pattern it can't read is a hit:
            # the check fails closed
            try:
                rx = re.compile(pat, re.I if opt else 0)
                hit = any(rx.search(t) for t in text.split('\n'))
            except re.error:
                hit = True
        if hit:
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


def check_commit(manifest, commit, repo=KIT):
    """The test must be of a commit with the release commit's image inputs (empty: it is).
    Returns the refusal text otherwise."""
    h = kit_hash(manifest)
    if not h:
        return 'the manifest names no commit (kitRevision %r): a build with no git commit, or an unknown one, proves nothing' % manifest.get('kitRevision')
    if not commit:
        return 'no release commit'
    try:
        tested = git(repo, 'rev-parse', '--verify', '--quiet', h + '^{commit}').strip()
        released = git(repo, 'rev-parse', '--verify', commit + '^{commit}').strip()
        a, b = image_hash(tested, repo), image_hash(released, repo)
    except ValueError as e:
        return 'cannot compare the tested commit %s with %s: %s' % (h, commit[:12], e)
    if a != b:
        return ('the image inputs of the tested commit %s (%s) differ from those of the release commit %s (%s)'
                % (h, a[:12], released[:12], b[:12]))
    return ''


def evidence(release, result, log, manifest, image=None):
    passed = [l for l in result.split('\n') if l.startswith('RESULT:')]
    if passed != ['RESULT: PASS']:
        raise ValueError('RESULT says %s, not one RESULT: PASS' % (passed or 'nothing'))
    profile = manifest.get('profile', '?')
    # A CI run writes this file before its RESULT has a 'finished' line: its 'started' day then
    finished = next((l.split(' ', 1)[1] for w in ('finished ', 'started ') for l in result.split('\n') if l.startswith(w)), '?')
    title = 'W11Kit %s' % release if release else 'W11Kit (no version yet; image inputs %s)' % (image or '?')[:12]
    md = ['# %s: VM test evidence, profile `%s`' % (title, profile), '',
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
          '| Tested | %s |' % finished[:10]]
    if image:
        md += ['| Image-input hash | `%s` |' % image]
    md += ['', '## Update files', '']
    md += ['- `%s`' % u for u in manifest.get('updates', [])]
    if image:
        md += ['', '## Image inputs', '',
               'The test counts for any commit with this hash: the git object ids of `config`,',
               '`payload`, `profiles`, `scripts`, `launchers` and each top-level `*.cmd` file, one line',
               '`<id> <path>` each, sorted by path, then SHA-256. Recompute it from the release',
               'tag with plain git (`<tag>` is the release tag):', '', '```', RECIPE, '```']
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
    ap.add_argument('results', nargs='?')
    ap.add_argument('--image-hash', metavar='COMMIT', help='print the image-input hash of COMMIT and stop')
    ap.add_argument('--repo', default=KIT, help='the git folder for --image-hash and the commit check (default: this kit)')
    ap.add_argument('--release', help='the release version, e.g. 0.1.1-beta (default: none: the title says no version yet)')
    ap.add_argument('--manifest', help='the build manifest (default: next to the ISO in RESULT, else that ISO\'s manifest in the results folder)')
    ap.add_argument('--commit', help='the commit being released (default: this kit folder\'s HEAD)')
    ap.add_argument('--out', help='output file (default: evidence-<profile>.md here)')
    a = ap.parse_args()
    if a.image_hash:
        try:
            print(image_hash(a.image_hash, a.repo))
        except ValueError as e:
            sys.exit('IMAGE HASH FAILED: %s' % e)
        return
    if not a.results:
        ap.error('the results folder is needed')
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
    wrong = check_commit(manifest, commit, a.repo)
    if wrong:
        sys.exit('EVIDENCE REFUSED: %s' % wrong)
    try:
        released = git(a.repo, 'rev-parse', '--verify', commit + '^{commit}').strip()
        text = evidence(a.release, result, log, manifest, image_hash(released, a.repo))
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
