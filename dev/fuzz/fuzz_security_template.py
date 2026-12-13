#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Fuzzes the security template (GptTmpl.inf) reader and merge of scripts/Import-Baseline.py.

The input is a GptTmpl.inf file. The reader (read_inf) either refuses it with a message
(SystemExit; see REFUSED below) or returns its sections. For sections, the merge
(merge_inf) gives a template that:

  - starts with the [Unicode] and [Version] sections the kit writes
  - reads back without an error, as the build and secedit read security.inf
  - has each entry once per section: a later line for the same setting replaces the
    earlier one (the setting's name before '=', in any case)
  - is stable: merging what it reads back gives the same text, and merging the template
    with itself (a later GPO that sets the same entries) changes nothing

Run: python3 dev/fuzz/fuzz_security_template.py [CORPUS_DIR] -max_total_time=60
(more in dev/fuzz/fuzzkit.py).
"""
import os
import sys

import atheris

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuzzkit  # noqa: E402

ib = fuzzkit.load('Import-Baseline.py')
# read_inf refuses a bad file with a message (SystemExit), never another exception
REFUSED = (SystemExit,)
BOM = b'\xff\xfe'
HEAD = '[Unicode]\r\nUnicode=yes\r\n[Version]\r\nsignature="$CHICAGO$"\r\nRevision=1\r\n'


def inf(text):
    return BOM + text.replace('\n', '\r\n').encode('utf-16le')


SEEDS = [
    inf('[Unicode]\nUnicode=yes\n[Version]\nsignature="$CHICAGO$"\nRevision=1\n'),
    inf('[Unicode]\nUnicode=yes\n[System Access]\nMinimumPasswordLength = 14\nLockoutBadCount = 10\n'
        'EnableGuestAccount = 0\n[Version]\nsignature="$CHICAGO$"\nRevision=1\n'),
    inf('[Privilege Rights]\nSeDebugPrivilege = *S-1-5-32-544\nSeNetworkLogonRight = *S-1-5-32-544,*S-1-5-32-555\n'
        '; a comment\n\n[Registry Values]\nMACHINE\\Software\\Example\\Value=4,1\n'
        'MACHINE\\Software\\Example\\Text=1,"text"\n'),
    inf('[Service General Setting]\n"ExampleService",4,""\n"Other",2,"D:AR(A;;CCLCSWRPWPDTLOCRRC;;;SY)"\n'
        '[Registry Keys]\n"MACHINE\\SOFTWARE\\Example",0,"D:PAR(A;CI;KA;;;BA)"\n'
        '[File Security]\n"%SystemRoot%\\example.exe",2,"D:P(A;;FA;;;BA)"\n'),
    inf('[system access]\nminimumpasswordlength = 11\n[SYSTEM ACCESS]\nPasswordHistorySize = 24\n'),
    inf('[System Access]\nLockoutBadCount = 10\nlockoutbadcount = 5\n'),
    inf('Orphan = 1\n'),
    b'[System Access]\r\n',
]


def read(b):
    try:
        return ib.read_inf(b, 'fuzz')
    except REFUSED:
        return None


def once(text):
    """No setting twice in a section. The identity is worked out here, apart from the
    script's inf_entry_key, for the sections of name=value lines."""
    sec, seen = None, set()
    for line in text.split('\r\n'):
        if line.startswith('[') and line.endswith(']') and line == line.strip():
            sec, seen = line[1:-1].lower(), set()
        elif line and sec not in ('service general setting', 'registry keys', 'file security'):
            key = line.split('=', 1)[0].strip().lower()
            fuzzkit.check(key not in seen, f'{key} twice in [{sec}]')
            seen.add(key)


def check(raw):
    secs = read(raw)
    if secs is None:
        return
    merged = ib.merge_inf([('a', secs)])
    fuzzkit.check(merged.startswith(HEAD), merged[:80])
    once(merged)
    back = ib.read_inf(BOM + merged.encode('utf-16le'), 'merged')
    fuzzkit.check(ib.merge_inf([('b', back)]) == merged, 'the merged template does not read back to itself')
    fuzzkit.check(ib.merge_inf([('a', secs), ('b', secs)]) == merged, 'merging a template with itself changes it')


def test_one_input(data):
    check(data)


if __name__ == '__main__':
    args = fuzzkit.fuzzer_args(test_one_input, SEEDS)
    if args:
        atheris.Setup(args, test_one_input)
        atheris.Fuzz()
