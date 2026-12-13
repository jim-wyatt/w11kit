#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Fuzzes the Registry.pol reader and writer of scripts/Import-Baseline.py.

The input is a Registry.pol file. The reader (parse_pol) either refuses it with a message
(SystemExit, and nothing else; see REFUSED below) or returns records. For records, every check of the import
holds:

  - each record is kept as readable data or as hex, never both and never neither
  - the records re-encode to the same bytes (write_pol), so a file the reader takes is
    never refused by the import's own byte-for-byte check
  - the same holds after the JSON round trip that registry-*.json makes
    (what Apply-Policy.ps1 reads), and the re-encoded file parses to the same records

Run: python3 dev/fuzz/fuzz_registry_pol.py [CORPUS_DIR] -max_total_time=60
(more in dev/fuzz/fuzzkit.py).
"""
import json
import os
import struct
import sys

import atheris

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fuzzkit  # noqa: E402

ib = fuzzkit.load('Import-Baseline.py')
# parse_pol refuses a bad file with a message (SystemExit), never another exception
REFUSED = (SystemExit,)


def u16(s):
    return s.encode('utf-16le')


def pol(records):
    """A Registry.pol written by hand, independent of write_pol: [(key, name, type, data)]."""
    out = b'PReg\x01\x00\x00\x00'
    for key, name, typ, data in records:
        out += (u16('[') + u16(key + '\0') + u16(';') + u16(name + '\0') + u16(';') + struct.pack('<I', typ) + u16(';')
                + struct.pack('<I', len(data)) + u16(';') + data + u16(']'))
    return out


K = r'Software\Policies\Example'
SEEDS = [
    b'PReg\x01\x00\x00\x00',
    pol([(K, 'Number', 4, struct.pack('<I', 1))]),
    pol([(K, 'Text', 1, u16('Value\0')), (K, 'Path', 2, u16('%SystemRoot%\\x\0'))]),
    pol([(K, 'List', 7, u16('one\0two words\0\0')), (K, 'Big', 11, struct.pack('<Q', 2 ** 40))]),
    pol([(K, '**del.Old', 1, u16(' \0')), (K + r'\Sub', '**delvals.', 1, u16(' \0'))]),
    pol([(K, 'Odd', 1, b'A\x00B'), (K, 'Short', 4, b'\x01\x00'), (K, 'Bin', 3, b'\x00\xff'), (K, 'None', 0, b'')]),
    pol([(K, 'Empty', 1, u16('\0')), (K, 'EmptyList', 7, b'\0\0\0\0'), (K, 'Unknown', 99, b'\x01')]),
]


def check(raw):
    try:
        parsed = ib.parse_pol(raw, 'fuzz')
    except REFUSED:
        return
    records = [ib.to_record('gpo', *r) for r in parsed]
    for r in records:
        fuzzkit.check(('data' in r) != ('hex' in r), r)
    again = ib.write_pol(records)
    fuzzkit.check(again == raw, 'the records do not re-encode to the file the reader took')
    from_json = json.loads(json.dumps(records, ensure_ascii=True))
    fuzzkit.check(ib.write_pol(from_json) == raw, 'the JSON round trip changes the records')
    fuzzkit.check(ib.parse_pol(again, 'again') == parsed)


def test_one_input(data):
    check(data)


if __name__ == '__main__':
    args = fuzzkit.fuzzer_args(test_one_input, SEEDS)
    if args:
        atheris.Setup(args, test_one_input)
        atheris.Fuzz()
