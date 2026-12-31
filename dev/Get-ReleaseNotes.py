#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""Prints one version's section of docs/CHANGELOG.md, ready for its GitHub release page.

    python3 dev/Get-ReleaseNotes.py <version>        e.g. 0.1.1-beta

The changelog's links are relative to docs/, and GitHub's release page resolves them against
another folder, so they would lead nowhere there. Each one becomes the full address of that file
in the release's own tag. A missing section, or a link that leaves the repository, is an error.
"""
import os
import posixpath
import re
import sys

KIT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHANGELOG = 'docs/CHANGELOG.md'
URL = 'https://github.com/jim-wyatt/w11kit/blob'


def section(text, version):
    """The lines under '## <version>', up to the next '## ' heading, without blank ends."""
    m = re.search(r'^## %s(?=[:\s]|\Z)[^\n]*\n(.*?)(?=^## |\Z)' % re.escape(version), text, re.M | re.S)
    if not m or not m.group(1).strip():
        raise ValueError("no section '## %s' in %s" % (version, CHANGELOG))
    return m.group(1).strip() + '\n'


def absolute(text, tag):
    """text with every relative Markdown link as the address of that file in the tag."""
    def link(m):
        target = m.group(1)
        if re.match(r'[a-z][a-z0-9+.-]*:', target, re.I):
            return m.group(0)
        path, hash_, anchor = target.partition('#')
        full = posixpath.normpath(posixpath.join(posixpath.dirname(CHANGELOG), path)) if path else CHANGELOG
        if full.startswith(('..', '/')):
            raise ValueError('link outside the repository: %s' % target)
        return '](%s/%s/%s%s%s)' % (URL, tag, full, hash_, anchor)
    return re.sub(r'\]\(([^)\s]+)\)', link, text)


def main():
    if len(sys.argv) != 2 or sys.argv[1].startswith('-'):
        sys.exit(__doc__)
    version = sys.argv[1]
    with open(os.path.join(KIT, CHANGELOG), encoding='utf-8') as f:
        text = f.read()
    try:
        sys.stdout.write(absolute(section(text, version), 'v' + version))
    except ValueError as e:
        sys.exit('RELEASE NOTES FAILED: %s' % e)


if __name__ == '__main__':
    main()
