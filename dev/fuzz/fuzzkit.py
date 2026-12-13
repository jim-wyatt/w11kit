# SPDX-License-Identifier: MIT
# SPDX-FileCopyrightText: 2026 The W11Kit contributors
"""What every harness in dev/fuzz shares: loading a kit script as a module, with Atheris
coverage on its functions, and the fuzzer's arguments, with the harness's seed inputs.

A harness is run as

    python3 dev/fuzz/fuzz_<name>.py [CORPUS_DIR] [libFuzzer flags]
    python3 dev/fuzz/fuzz_<name>.py --seeds-only

CORPUS_DIR is where libFuzzer keeps the inputs that reach new code (a temporary folder
if none is given); the harness writes its seeds there first. -max_total_time=60 stops
after 60 seconds; without it the fuzzer runs until it finds a crash. --seeds-only runs
the seeds once each through the same checks and stops (a quick regression run). A crash
leaves crash-<hash> in the current folder: run the harness with that file as its only
argument to reproduce it.

The seeds are written in code, by hand: no Microsoft file and no baseline data is in the
repository. Needs atheris (pinned with hashes in .github/requirements-fuzz.txt).
"""
import hashlib
import importlib.util
import os
import sys
import tempfile

import atheris

KIT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.dont_write_bytecode = True


def check(condition, message=''):
    """A harness's invariant. Not assert: python -O removes asserts, and a fuzzer must never
    stop checking."""
    if not condition:
        raise AssertionError(message)


def load(name, folder='scripts'):
    """A kit script as a module (its main() does not run), with coverage on its own
    functions (atheris.instrument_func), so the fuzzer can steer by what they do."""
    atheris.enabled_hooks.add('RegEx')
    atheris.enabled_hooks.add('str')
    path = os.path.join(KIT, folder, name)
    sys.path.insert(0, os.path.dirname(path))      # the script's own imports (kitfetch)
    spec = importlib.util.spec_from_file_location(name.replace('-', '_').replace('.py', ''), path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    for obj in list(vars(mod).values()):
        if callable(obj) and getattr(obj, '__module__', None) == mod.__name__ and hasattr(obj, '__code__'):
            atheris.instrument_func(obj)
    return mod


def fuzzer_args(test_one_input, seeds):
    """The arguments for atheris.Setup, with the seeds (a list of bytes) written into the
    corpus folder; None after --seeds-only, which runs the seeds itself."""
    args = sys.argv[1:]
    if args == ['--seeds-only']:
        for s in seeds:
            test_one_input(s)
        print(f'{os.path.basename(sys.argv[0])}: {len(seeds)} seed(s) passed')
        return None
    dirs = [a for a in args if not a.startswith('-') and os.path.isdir(a)]
    if not dirs and not any(os.path.isfile(a) for a in args if not a.startswith('-')):
        dirs = [tempfile.mkdtemp(prefix='w11kit-fuzz-')]
        args.insert(0, dirs[0])
    if dirs:
        for s in seeds:
            with open(os.path.join(dirs[0], 'seed-' + hashlib.sha256(s).hexdigest()), 'wb') as f:
                f.write(s)
    return [sys.argv[0]] + args
