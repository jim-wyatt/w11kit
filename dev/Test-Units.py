#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Unit tests for the kit's pure Python logic (standard library only):

    python3 dev/Test-Units.py

Import-Baseline.py: the Registry.pol reader and writer (byte-identical round trip, the
delete markers, odd data kept as hex), the security-template merge (later wins per entry,
section names without regard to case) and the audit CSV merge (later wins per subcategory).
Get-Updates.py: the catalog result parsing and the choice of the newest month.
kitfetch.py: a URL that is not https:// is refused before anything is opened.
dev/Get-ReleaseEvidence.py: only a passed test of a commit with the released commit's image-input
hash, and nothing private in the output.
The launchers: the menu lists each one, and cmd.exe never reads on in a file an update changed.

No network, no files outside a temporary folder. dev/Test-KitSyntax.sh and the lint
workflow run it.
"""
import importlib.util
import os
import re
import struct
import sys
import unittest

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.dont_write_bytecode = True


def load(name, folder='scripts'):
    """A script with a dash in its name, as a module (its main() does not run)."""
    path = os.path.join(KIT, folder, name)
    spec = importlib.util.spec_from_file_location(name.replace('-', '_').replace('.py', ''), path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


ib = load('Import-Baseline.py')
gu = load('Get-Updates.py')
ev = load('Get-ReleaseEvidence.py', 'dev')
rn = load('Get-ReleaseNotes.py', 'dev')
import kitfetch  # noqa: E402  (scripts/ is on the path once Get-Updates.py is loaded)


def u16(s):
    return s.encode('utf-16le')


def pol(records):
    """A Registry.pol built by hand, independent of write_pol: [(key, name, type, data)]."""
    out = b'PReg\x01\x00\x00\x00'
    for key, name, typ, data in records:
        out += (u16('[') + u16(key + '\0') + u16(';') + u16(name + '\0') + u16(';') + struct.pack('<I', typ) + u16(';')
                + struct.pack('<I', len(data)) + u16(';') + data + u16(']'))
    return out


class ReleaseNotes(unittest.TestCase):
    TEXT = """# Changelog

## 1.2.0-beta: a title (2026-01-02)

[a](dev/A.md#x) [b](../README.md) [c](#here) <https://e.invalid/> [d](https://e.invalid/d)
[e](../.github/SECURITY.md#y)

## 1.1.0: older

old
"""

    def test_section_and_links(self):
        got = rn.absolute(rn.section(self.TEXT, '1.2.0-beta'), 'v1.2.0-beta')
        base = '](%s/v1.2.0-beta/' % rn.URL
        self.assertEqual(got, '[a%sdocs/dev/A.md#x) [b%sREADME.md) [c%sdocs/CHANGELOG.md#here) <https://e.invalid/> '
                              '[d](https://e.invalid/d)\n[e%s.github/SECURITY.md#y)\n' % ((base,) * 4))

    def test_refused(self):
        self.assertRaises(ValueError, rn.section, self.TEXT, '1.2.0')    # not the final of a beta
        self.assertRaises(ValueError, rn.section, self.TEXT, '9.9.9')
        self.assertRaises(ValueError, rn.absolute, '[x](../../x.md)', 'v1')


class RegistryPol(unittest.TestCase):
    RAW = [
        (r'Software\Policies\Kit', 'Number', 4, struct.pack('<I', 0x80000001)),
        (r'Software\Policies\Kit', 'Text', 1, u16('Block\0')),
        (r'Software\Policies\Kit', 'Expand', 2, u16('%SystemRoot%\\x\0')),
        (r'Software\Policies\Kit', 'List', 7, u16('a\0b c\0\0')),
        (r'Software\Policies\Kit', 'Big', 11, struct.pack('<Q', 2 ** 40 + 5)),
        (r'Software\Policies\Kit', '**del.Gone', 1, u16(' \0')),
        (r'Software\Policies\Kit\List', '**delvals.', 1, u16(' \0')),
        (r'Software\Policies\Kit', 'Empty', 1, u16('\0')),
        (r'Software\Policies\Kit', 'OddText', 1, b'\x41\x00\x42'),        # not valid UTF-16: kept as hex
        (r'Software\Policies\Kit', 'ShortNumber', 4, b'\x01\x00'),        # a DWORD of 2 bytes: kept as hex
        (r'Software\Policies\Kit', 'Binary', 3, b'\x00\x01\xfe\xff'),
        (r'Software\Policies\Kit', 'NoData', 0, b''),
    ]

    def records(self):
        return [ib.to_record('gpo', *r) for r in ib.parse_pol(pol(self.RAW), 'test')]

    def test_parse_reads_every_record(self):
        self.assertEqual(ib.parse_pol(pol(self.RAW), 'test'), self.RAW)

    def test_round_trip_is_byte_identical(self):
        self.assertEqual(ib.write_pol(self.records()), pol(self.RAW))

    def test_readable_values(self):
        by = {r['valueName']: r for r in self.records()}
        self.assertEqual(by['Number']['data'], 0x80000001)
        self.assertEqual(by['Number']['type'], 'REG_DWORD')
        self.assertEqual(by["Text"]["data"], "Block")
        self.assertEqual(by['List']['data'], ['a', 'b c'])
        self.assertEqual(by['Big']['data'], 2 ** 40 + 5)
        self.assertEqual(by['Empty']['data'], '')
        self.assertEqual(by['**del.Gone']['data'], ' ')

    def test_odd_data_is_kept_as_hex(self):
        by = {r['valueName']: r for r in self.records()}
        for name in 'OddText', 'ShortNumber', 'Binary':
            self.assertNotIn('data', by[name], name)
            self.assertIn('hex', by[name], name)
        self.assertEqual(by['Binary']['hex'], '0001feff')

    def test_bad_files_are_refused(self):
        good = pol(self.RAW[:1])
        for bad in (b'XReg\x01\x00\x00\x00', good[:-2], good[:20], good + u16('['),
                    b'PReg\x01\x00\x00\x00[\x00\x00\xdc\x00\x00'):   # a lone surrogate in a key
            with self.assertRaises(SystemExit, msg=repr(bad[:12])):
                ib.parse_pol(bad, 'test')


class SecurityTemplate(unittest.TestCase):
    @staticmethod
    def inf(text):
        return b'\xff\xfe' + u16(text.replace('\n', '\r\n'))

    def test_read_and_merge_later_wins(self):
        a = ib.read_inf(self.inf('[Unicode]\nUnicode=yes\n[System Access]\nMinimumPasswordLength = 14\nLockoutBadCount = 10\n'
                                 '[Privilege Rights]\nSeDebugPrivilege = *S-1-5-32-544\n; a comment\n'), 'a')
        b = ib.read_inf(self.inf('[system access]\nminimumpasswordlength = 11\n[Registry Values]\nMACHINE\\X\\Y=4,1\n'), 'b')
        text = ib.merge_inf([('a', a), ('b', b)])
        self.assertTrue(text.startswith('[Unicode]\r\nUnicode=yes\r\n[Version]\r\n'))
        self.assertIn('minimumpasswordlength = 11', text)
        self.assertNotIn('MinimumPasswordLength = 14', text)
        self.assertIn('LockoutBadCount = 10', text)
        self.assertIn('SeDebugPrivilege = *S-1-5-32-544', text)
        self.assertEqual(text.lower().count('[system access]'), 1)
        self.assertNotIn('comment', text)

    def test_entry_identity(self):
        self.assertEqual(ib.inf_entry_key('Service General Setting', '"seclogon",4,""'), 'seclogon')
        self.assertEqual(ib.inf_entry_key('Registry Values', 'MACHINE\\A\\B=4,1'), 'machine\\a\\b')

    def test_wrong_encoding_is_refused(self):
        with self.assertRaises(SystemExit):
            ib.read_inf(b'[System Access]\r\n', 'ansi')
        for bad in (b'\xff\xfe\x00\xdc', b'\xff\xfe[\x00a\x00]\x00\n'):   # a lone surrogate; odd length
            with self.assertRaises(SystemExit):
                ib.read_inf(bad, 'not UTF-16')
        with self.assertRaises(SystemExit):
            ib.read_inf(self.inf('Orphan = 1\n'), 'no section')


class AuditCsv(unittest.TestCase):
    def test_later_wins_per_subcategory(self):
        head = ib.AUDIT_HEADER
        g1, g2 = '{0CCE922B-69AE-11D9-BED3-505054503030}', '{0CCE9228-69AE-11D9-BED3-505054503030}'
        a = f'{head}\n,System,Process Creation,{g1},Success,,1\n,System,Sensitive Privilege Use,{g2},Success,,1\n'
        b = f'{head}\n,System,Process Creation,{g1.lower()},Success and Failure,,3\n'
        out = ib.merge_audit([('a', a), ('b', b)]).split('\r\n')
        self.assertEqual(out[0], head)
        self.assertEqual(len([ln for ln in out if ln]), 3)
        self.assertIn(f',System,Process Creation,{g1.lower()},Success and Failure,,3', out)
        self.assertIn(f',System,Sensitive Privilege Use,{g2},Success,,1', out)

    def test_bad_csv_is_refused(self):
        with self.assertRaises(SystemExit):
            ib.merge_audit([('x', 'Not,the,header\n')])
        with self.assertRaises(SystemExit):
            ib.merge_audit([('x', ib.AUDIT_HEADER + '\nonly,three,fields\n')])


class UpdateCatalog(unittest.TestCase):
    PAGE = """
      <a id='11111111-1111-1111-1111-111111111111_link' href='#' class='x'>
          2026-09 Cumulative Update Preview for Windows 11, version 26H2 for x64-based Systems (KB5124010) (26300.9550)
      </a>
      <a id='22222222-2222-2222-2222-222222222222_link' href='#'>2026-10 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5129999) (26300.9700)</a>
      <a id='33333333-3333-3333-3333-333333333333_link' href='#'>2026-10 Cumulative Update for Windows 11, version 26H2 for arm64-based Systems (KB5129999) (26300.9700)</a>
      <a id='44444444-4444-4444-4444-444444444444_link' href='#'>2026-09 Cumulative Update for Windows 11, version 26H2 for x64-based Systems (KB5120000) (26300.9500)</a>
      <a id='55555555-5555-5555-5555-555555555555_link' href='#'>2026-10 Cumulative Update for Microsoft server operating system version 26H2 for x64-based Systems (KB5129999)</a>
      <a id='not-a-guid_link'>ignored &amp; skipped</a>
    """

    def setUp(self):
        class Page:
            def read(_self):
                return self.PAGE.encode()
        self.saved = gu.get, gu.retry
        gu.get = lambda url, data=None: Page()
        gu.retry = lambda what, fn, ok: fn()

    def tearDown(self):
        gu.get, gu.retry = self.saved

    def test_search_reads_ids_and_titles(self):
        hits = gu.search('anything')
        self.assertEqual(len(hits), 5)
        self.assertEqual(hits[0][0], '11111111-1111-1111-1111-111111111111')
        self.assertEqual(hits[0][1], '2026-09 Cumulative Update Preview for Windows 11, version 26H2 for x64-based Systems (KB5124010) (26300.9550)')

    def test_pick_wants_exactly_one_client_entry(self):
        self.assertEqual(gu.pick('KB5129999', '26H2', 'x64')[0], '22222222-2222-2222-2222-222222222222')
        with self.assertRaises(SystemExit):
            gu.pick('KB0000000', '26H2', 'x64')

    def test_newest_takes_the_latest_month_and_honours_exclude(self):
        title = 'Cumulative Update for Windows 11, version {release} for {arch}-based Systems'
        found = gu.newest(title, '26H2', 'x64', exclude=['Preview'])
        self.assertEqual([(f[0], f[1], f[2]) for f in found], [('2026-10', 'KB5129999', '26300.9700')])

    def test_build_key_orders_builds_as_numbers(self):
        self.assertGreater(gu.build_key('26300.10000'), gu.build_key('26300.9700'))
        self.assertEqual(gu.build_key(None), (0,))


class HttpsOnly(unittest.TestCase):
    def test_other_schemes_are_refused(self):
        for url in ('http://example.invalid/a.msu', 'file:///etc/passwd', 'ftp://example.invalid/a',
                    'HTTP://example.invalid/a', 'example.invalid/a'):
            with self.assertRaises(ValueError, msg=url):
                kitfetch.get(url)


class HonestUserAgent(unittest.TestCase):
    def test_no_browser_no_version_no_address(self):
        self.assertEqual(kitfetch.UA, {'User-Agent': 'W11Kit'})


class ReleaseEvidence(unittest.TestCase):
    MANIFEST = {
        'profile': 'test-pc', 'profileName': 'Test PC', 'builtVersion': '10.0.26300.1',
        'updates': ['windows11.0-kb1-x64_aa.msu'], 'securityBaselines': ['B.zip (SHA-256 00)'],
        'verification': 'passed (logs\\verify.txt)', 'bootVerification': 'passed (logs\\b.txt)',
        'sourceIso': 'C:\\Users\\Someone\\Downloads\\w.iso',
        'computerName': {'name': 'TEST-PC'},
        'builtinAccounts': {'administrator': 'Renamedadmin', 'guest': 'Renamedguest'},
        'settings': {'computerName': 'TEST-PC',
                     'accounts': {'admin': 'Owneradmin', 'user': 'Owneruser', 'expectedExtra': ['ci-account']}},
    }
    LOG = ('[21:00:00] Creating VM\n\n================ VM TEST SUMMARY (Hyper-V) ================\n'
           'ISO: w.iso\nPostInstall finished: x  kit=build (git 0123abc)\n'
           'Validation: 0 unexpected FAIL/WARN\n\nWindows Setup errors (setuperr.log):\n  C:\\x\n')
    RESULT = 'started x\nRESULT: PASS\nfinished 2026-12-11T21:29:57\n'

    def test_passed_test_gives_clean_evidence(self):
        text = ev.evidence('1.0', self.RESULT, self.LOG, self.MANIFEST)
        self.assertIn('RESULT: PASS', text)
        self.assertIn('Validation: 0 unexpected FAIL/WARN', text)
        self.assertNotIn('Setup errors', text)
        self.assertNotIn('0123abc', text)          # a private commit hash
        self.assertEqual(ev.check(text, ev.secrets_of(self.MANIFEST)), [])

    def test_run_evidence_has_no_version_and_dates_from_started(self):
        # A CI run writes the file right after the pass: no version yet, no 'finished' line yet
        result = 'started 2026-12-11T20:00:00 run 7\nbuilt x\nRESULT: PASS\n'
        text = ev.evidence(None, result, self.LOG, self.MANIFEST, 'a' * 64)
        self.assertTrue(text.startswith('# W11Kit (no version yet; image inputs aaaaaaaaaaaa)'))
        self.assertIn('| Tested | 2026-12-11 |', text)
        self.assertIn('| Image-input hash | `%s` |' % ('a' * 64), text)
        self.assertEqual(ev.check(text, ev.secrets_of(self.MANIFEST)), [])
        self.assertIn('# W11Kit 1.0:', ev.evidence('1.0', result, self.LOG, self.MANIFEST))

    def test_deny_list_without_grep(self):
        # The build PC has no grep on its PATH: the same lines must still be caught there
        import shutil
        import tempfile
        with tempfile.NamedTemporaryFile('w', suffix='.txt', delete=False, encoding='utf-8') as f:
            f.write('# comment\nsecret-word\nCASE:Exact[A-Z]+\n(unclosed\n')
        old = shutil.which
        try:
            shutil.which = lambda name, *a, **k: None
            hits = ev.denied('a Secret-Word here', f.name)
            self.assertIn('deny-list line 2', hits)
            self.assertNotIn('deny-list line 3', hits)           # case-sensitive line, no match
            self.assertIn('deny-list line 3', ev.denied('ExactABC', f.name))
            self.assertIn('deny-list line 4', hits)              # a pattern re can't read fails closed
            self.assertEqual(ev.denied('nothing', os.devnull), [])
        finally:
            shutil.which = old
            os.unlink(f.name)

    def test_failed_test_is_refused(self):
        with self.assertRaises(ValueError):
            ev.evidence('1.0', 'RESULT: FAIL\n', self.LOG, self.MANIFEST)
        with self.assertRaises(ValueError):
            ev.evidence('1.0', 'started x\n', self.LOG, self.MANIFEST)

    def test_private_values_are_caught(self):
        secrets = ev.secrets_of(self.MANIFEST)
        for word in ('Renamedadmin', 'renamedguest', 'Owneruser', 'ci-account'):
            self.assertTrue(ev.check('a line with %s in it' % word, secrets), word)
        self.assertTrue(ev.check('see C:\\ProgramData\\x', secrets))
        self.assertEqual(ev.check('Profile: test-pc; config\\vm-expected.json', secrets), [])
        for path in ('C:/Users/x', '\\\\server\\share', '/mnt/c/W11Kit', '/home/0test'):
            self.assertTrue(ev.check('at %s' % path, secrets), path)
        self.assertTrue(ev.check('kit=build (git 0123abc)', ev.secrets_of(dict(self.MANIFEST, kitRevision='build-1 (git 0123abc)'))))
        # whole words: a private value inside a longer word is not a hit
        self.assertEqual(ev.check('Owneruserland', secrets), [])

    def test_image_input_hash(self):
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            def g(*a):
                return subprocess.run(['git', '-C', d, '-c', 'user.name=t', '-c', 'user.email=t@t', '-c',  # nosec B607
                                       'commit.gpgsign=false'] + list(a), check=True,
                                      capture_output=True, text=True).stdout.strip()

            def put(path, text):
                full = os.path.join(d, path)
                os.makedirs(os.path.dirname(full), exist_ok=True)
                with open(full, 'w') as f:
                    f.write(text)

            def commit(msg):
                g('add', '-A')
                g('commit', '-q', '-m', msg)
                return g('rev-parse', 'HEAD')
            g('init', '-q')
            for n in ('config', 'payload', 'profiles', 'scripts'):
                put(n + '/a.txt', n)
            put('Run-Build.cmd', 'x')
            put('docs/a.md', 'a')
            c1 = commit('one')
            put('docs/a.md', 'changed')
            put('dev/tool.sh', 'x')
            put('README.md', 'r')
            c2 = commit('docs only')
            self.assertEqual(ev.image_hash(c1, d), ev.image_hash(c2, d))
            put('payload/a.txt', 'changed')
            c3 = commit('payload')
            self.assertNotEqual(ev.image_hash(c2, d), ev.image_hash(c3, d))
            put('Run-Build.cmd', 'y')
            c4 = commit('launcher')
            self.assertNotEqual(ev.image_hash(c3, d), ev.image_hash(c4, d))
            put('New.cmd', 'z')
            c5 = commit('new launcher')
            self.assertNotEqual(ev.image_hash(c4, d), ev.image_hash(c5, d))
            put('launchers/Run-Build.cmd', 'z')
            c6 = commit('launchers folder')
            self.assertNotEqual(ev.image_hash(c5, d), ev.image_hash(c6, d))
            put('launchers/Run-Build.cmd', 'changed')
            c7 = commit('launcher in the folder')
            self.assertNotEqual(ev.image_hash(c6, d), ev.image_hash(c7, d))
            # the check: same inputs pass, changed inputs and unknown commits are refused
            m = dict(self.MANIFEST, kitRevision='build-1 (git %s)' % c1[:7])
            self.assertEqual(ev.check_commit(m, c2, d), '')
            self.assertIn('differ', ev.check_commit(m, c3, d))
            self.assertTrue(ev.check_commit(dict(self.MANIFEST, kitRevision='build-1 (git 0123abc)'), c2, d))
            self.assertTrue(ev.check_commit(dict(self.MANIFEST, kitRevision='build-1'), c2, d))   # no commit named
            self.assertTrue(ev.check_commit(dict(self.MANIFEST, kitRevision='build-1 (git %s-dirty)' % c1[:7]), c2, d))
            # the recipe in the evidence gives the same hash
            for c in (c2, c7):   # without and with the launchers folder
                sh = ev.RECIPE.replace('<tag>', c)
                out = subprocess.run(['bash', '-c', 'cd "$0" && ' + sh, d], capture_output=True, text=True).stdout.split()[0]  # nosec B607
                self.assertEqual(out, ev.image_hash(c, d))
            # and MAINTAINING prints that same recipe
            with open(os.path.join(KIT, 'docs', 'dev', 'MAINTAINING.md'), encoding='utf-8') as f:
                self.assertIn(ev.RECIPE, f.read())
            text = ev.evidence('1.0', self.RESULT, self.LOG, self.MANIFEST, ev.image_hash(c2, d))
            self.assertIn(ev.image_hash(c2, d), text)
            self.assertEqual(ev.check(text, ev.secrets_of(self.MANIFEST)), [])

    def test_manifest_found_with_the_results(self):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            result = 'started x\nbuilt C:\\W11Kit\\work\\Win11Pro-Test.iso\nRESULT: PASS\n'
            self.assertIsNone(ev.find_manifest(d, result))        # the ISO is gone, nothing kept
            kept = os.path.join(d, 'Win11Pro-Test.iso.manifest.json')
            open(kept, 'w').close()
            self.assertEqual(ev.find_manifest(d, result), kept)
            self.assertIsNone(ev.find_manifest(d, 'started x\nRESULT: PASS\n'))   # no ISO named

    def test_deny_list_rules(self):
        import tempfile
        with tempfile.TemporaryDirectory() as d:
            deny, allow = os.path.join(d, 'deny'), os.path.join(d, 'allow')
            with open(deny, 'w') as f:
                f.write('# comment\nsecret-host\nCASE:UPPER\n')
            with open(allow, 'w') as f:
                f.write('secret-host.example\n')
            self.assertEqual(ev.denied('a Secret-Host here', deny, allow), ['deny-list line 2'])
            self.assertEqual(ev.denied('see secret-host.example', deny, allow), [])
            self.assertEqual(ev.denied('upper only in CAPS: UPPER', deny), ['deny-list line 3'])
            self.assertEqual(ev.denied('upper in lower case', deny), [])


class Launchers(unittest.TestCase):
    @staticmethod
    def read(*path):
        with open(os.path.join(KIT, *path), 'rb') as f:
            return f.read()

    def test_menu_lists_every_launcher(self):
        menu = re.findall(r"File = '([^']+)'", self.read('scripts', 'Start-KitMenu.ps1').decode())
        self.assertEqual(sorted(menu), sorted(os.listdir(os.path.join(KIT, 'launchers'))))

    def test_top_level(self):
        top = [n for n in os.listdir(KIT) if n.endswith('.cmd')]
        self.assertEqual(top, ['Start-W11Kit.cmd'])

    def test_last_part_is_one_block(self):
        files = [('launchers', n) for n in os.listdir(os.path.join(KIT, 'launchers'))] + [('Start-W11Kit.cmd',)]
        for f in files:
            text = self.read(*f).decode('ascii')
            self.assertEqual(text.count('\n'), text.count('\r\n'), f)
            # the kit's script, then nothing outside the block that started it
            self.assertRegex(text, r'\r\n\(\r\n    powershell [^\r\n]*\r\n(    [^\r\n]*\r\n)*    exit /b[^\r\n]*\r\n\)\r\n$', f)


if __name__ == '__main__':
    unittest.main(verbosity=1)
