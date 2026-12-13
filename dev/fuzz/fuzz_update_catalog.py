#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Fuzzes the Microsoft Update Catalog answer parsing of scripts/Get-Updates.py.

The input is a catalog page (the network answer: any bytes). The script's network call
(get) is replaced by one that returns the input, and its retry by a single try, so every
search and download dialog sees the same page. Nothing is downloaded. The functions
either stop with a message (SystemExit) or keep their promises:

  search    each hit is a GUID and a title with no space around it
  pick      exactly one entry, for the asked KB, release and architecture, not a server one
  newest    entries of one month only, the newest month on the page, none excluded
  links     download links with no quote in them
  discover  never moves the cumulative update (LCU) to a lower build than the pinned
            one, and pins only KB numbers it read on the page

Run: python3 dev/fuzz/fuzz_update_catalog.py [CORPUS_DIR] -max_total_time=60
(more in dev/fuzz/fuzzkit.py).
"""
import contextlib
import copy
import io
import os
import re
import sys

import atheris

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuzzkit  # noqa: E402

gu = fuzzkit.load('Get-Updates.py')
GUID = re.compile(r'[0-9a-f-]{36}')
LCU = 'Cumulative Update for Windows 11, version {release} for {arch}-based Systems'
CFG = {
    'release': '26H2', 'arch': 'x64',
    'updates': {'lcu': ['KB5100000'], 'dotnet': ['KB5100001'], 'safeos': [], 'setup': ['KB5100003']},
    'lcuBuild': '26300.9000',
    'discover': {
        'lcu': {'title': LCU, 'exclude': ['Preview']},
        'dotnet': {'title': 'Cumulative Update for .NET Framework 3.5 and 4.8.1 for Windows 11, version {release} for {arch}'},
        'safeos': {'title': 'Safe OS Dynamic Update for Windows 11, version {release} for {arch}-based Systems'},
        'setup': None,
    },
}


def row(uid, title):
    return f"<tr><td><a id='{uid}_link' href=\"javascript:void(0);\" onclick='goToDetails(\"{uid}\");'>\n    {title}\n</a></td></tr>\n"


U = ['%08d-1111-2222-3333-444444444444' % n for n in range(6)]
SEEDS = [s.encode('utf-8') for s in (
    '<html><body>No results</body></html>',
    row(U[0], '2026-10 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5129999) (26300.9700)'),
    row(U[0], '2026-09 Cumulative Update Preview for Windows 11, version 26H2 for x64-based Systems (KB5124010) (26300.9550)')
    + row(U[1], '2026-10 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5129999) (26300.9700)')
    + row(U[2], '2026-10 Cumulative Update for Windows 11, version 26H2 for arm64-based Systems (KB5129999) (26300.9700)')
    + row(U[3], '2026-10 Cumulative Update for Microsoft server operating system version 26H2 for x64-based Systems (KB5129999)')
    + row(U[4], '2026-10 Cumulative Update for .NET Framework 3.5 and 4.8.1 for Windows 11, version 26H2 for x64 (KB5129001)')
    + row(U[5], '2026-10 Safe OS Dynamic Update for Windows 11, version 26H2 for x64-based Systems (KB5129002)')
    + row('not-a-guid', 'ignored &amp; skipped'),
    "var downloadInformation = new Array();\ndownloadInformation[0].files[0].url = "
    "'https://catalog.s.download.windowsupdate.com/d/msdownload/update/software/secu/2026/10/"
    "windows11.0-kb5129999-x64_0123456789abcdef0123456789abcdef01234567.msu';\n",
    row(U[0], '2026-11 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5130000) (26300.8000)'),
    row(U[0], '2026-11 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5130000) (26300.10000)')
    + row(U[1], '2026-11 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5130001) (26300.95)')
    + row(U[4], '2026-11 Cumulative Update for .NET Framework 3.5 and 4.8.1 for Windows 11, version 26H2 for x64 (KB5130002)')
    + row(U[5], '2026-11 Safe OS Dynamic Update for Windows 11, version 26H2 for x64-based Systems (KB5130003)'),
)]


class Page:
    def __init__(self, data):
        self.data = data

    def read(self):
        return self.data


def build(b):
    """An OS build as numbers, written here apart from the script's build_key."""
    return tuple(int(x) for x in b.split('.'))


def stops(fn, *args):
    try:
        return fn(*args)
    except SystemExit:
        return None


def check(data):
    page = Page(data)
    gu.get = lambda url, data=None, timeout=60: page
    gu.retry = lambda what, fn, ok=None, **kw: fn()

    hits = gu.search('anything')
    for uid, title in hits:
        fuzzkit.check(GUID.fullmatch(uid), uid)
        fuzzkit.check(title == title.strip(), repr(title))
    on_page = {t for _, t in hits}

    picked = stops(gu.pick, 'KB5129999', '26H2', 'x64')
    if picked:
        t = picked[1].lower()
        fuzzkit.check(picked in hits and 'kb5129999' in t and 'version 26h2' in t and 'for x64' in t and 'server' not in t, picked)

    found = stops(gu.newest, LCU, '26H2', 'x64', ['Preview'])
    if found:
        months = {f[0] for f in found}
        fuzzkit.check(len(months) == 1, months)
        fuzzkit.check(all(f[3] in on_page and 'preview' not in f[3].lower() and f[1].startswith('KB') for f in found), found)

    for url in gu.links(U[0]):
        fuzzkit.check("'" not in url, url)

    cfg = copy.deepcopy(CFG)
    new = stops(gu.discover, cfg)
    if new:
        fuzzkit.check(build(new['lcuBuild']) >= build(CFG['lcuBuild']), new)
        kbs_on_page = set(re.findall(r'\((KB\d+)\)', ' '.join(on_page)))
        for folder in ('lcu', 'dotnet', 'safeos'):
            moved = set(new[folder]) - set(CFG['updates'][folder])
            fuzzkit.check(moved <= kbs_on_page, (folder, moved))
        fuzzkit.check(new['setup'] == CFG['updates']['setup'])


def test_one_input(data):
    with contextlib.redirect_stdout(io.StringIO()):
        check(data)


if __name__ == '__main__':
    args = fuzzkit.fuzzer_args(test_one_input, SEEDS)
    if args:
        atheris.Setup(args, test_one_input)
        atheris.Fuzz()
