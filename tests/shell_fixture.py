"""Invoke shell fixtures using the selected shell and explicit test doubles.

BusyBox ash can be built with standalone applet lookup. On those builds
an applet (e.g. date or df) can win over a same-named executable on PATH.
Make test doubles shell functions pointing to absolute fixture paths, so
the production script exercises the intended synthetic input in ALL shells.

The script is sourced in a fresh shell with its original $0 and arguments,
and the normal fake-command PATH still applies to child processes. Real
unmocked commands continue to use the selected shell/applet environment.
No production script or real-device code is modified by this helper.
"""
import os
from pathlib import Path
import re
import shlex
import subprocess


def run_shell_fixture(script, *args, mock_dir, env, **kwargs):
    shell = shlex.split(os.environ.get("TEST_SHELL", "sh"))
    functions = []
    for path in sorted(Path(mock_dir).iterdir()):
        if path.is_file() and os.access(path, os.X_OK):
            name = path.name
            if not re.fullmatch(r"[a-zA-Z_][a-zA-Z_0-9]*", name):
                raise ValueError(f"Invalid mock command name: {name}")
            functions.append(f'{name}() {{ {shlex.quote(str(path.resolve()))} "$@"; }}')
    source = "\n".join(functions + ['. "$0"'])
    return subprocess.run([*shell, "-c", source, str(Path(script).resolve()), *args],
                          env=env, **kwargs)
