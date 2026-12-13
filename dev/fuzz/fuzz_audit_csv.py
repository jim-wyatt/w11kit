#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Fuzzes the advanced audit CSV merge (merge_audit) of scripts/Import-Baseline.py.

The input is an audit.csv file, decoded as the import decodes it (UTF-8, with or without
a BOM; a file that is not UTF-8 is skipped here). The merge either refuses it with a
message (SystemExit) or gives a CSV that:

  - starts with the header auditpol expects, and has 7 fields in every row
  - has at most one row per subcategory (its GUID, or its name when the GUID is empty)
  - is stable: merging the result again, or merging the file with itself (a later GPO
    that sets the same subcategories), gives the same text

Run: python3 dev/fuzz/fuzz_audit_csv.py [CORPUS_DIR] -max_total_time=60
(more in dev/fuzz/fuzzkit.py).
"""
import os
import sys

import atheris

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuzzkit  # noqa: E402

ib = fuzzkit.load('Import-Baseline.py')
H = ib.AUDIT_HEADER
G1, G2 = '{00000000-1111-2222-3333-444444444444}', '{55555555-6666-7777-8888-999999999999}'
SEEDS = [s.encode('utf-8') for s in (
    f'{H}\r\n',
    f'{H}\r\n,System,Process Creation,{G1},Success,,1\r\n,System,Logon,{G2},Success and Failure,,3\r\n',
    f'﻿{H}\n,System,Process Creation,{G1.lower()},Failure,,2\n\n',
    f'{H}\n,System,Named Only,,Success,,1\n,System,named only,,No Auditing,,0\n',
    f'{H}\n,System,Process Creation,{G1},Success,,1\n,System,Process Creation,{G1},No Auditing,,0\n',
    f'Machine Name , Policy Target,Subcategory,Subcategory GUID,Inclusion Setting,Exclusion Setting,Setting Value\n',
    'Not,the,header\n',
    f'{H}\nonly,three,fields\n',
)]


def merge(text):
    try:
        return ib.merge_audit([('fuzz', text)])
    except SystemExit:
        return None


def check(raw):
    try:
        text = raw.decode('utf-8-sig')
    except UnicodeDecodeError:
        return
    out = merge(text)
    if out is None:
        return
    lines = out.split('\r\n')
    fuzzkit.check(lines[0] == H and lines[-1] == '', out[:80])
    keys = set()
    for ln in lines[1:-1]:
        f = ln.split(',')
        fuzzkit.check(len(f) == 7, ln)
        key = f[3].lower() or 'name:' + f[2].lower()
        fuzzkit.check(key not in keys, f'two rows for {key}')
        keys.add(key)
    fuzzkit.check(merge(out) == out, 'merging the result again changes it')
    fuzzkit.check(ib.merge_audit([('a', text), ('b', text)]) == out, 'merging a file with itself changes it')


def test_one_input(data):
    check(data)


if __name__ == '__main__':
    args = fuzzkit.fuzzer_args(test_one_input, SEEDS)
    if args:
        atheris.Setup(args, test_one_input)
        atheris.Fuzz()
