#!/usr/bin/env python3
"""Run a command with a temporary directory owned by this invocation."""

import os
import signal
import subprocess
import sys
import tempfile


def main(command):
    if not command:
        print("Usage: with-scratch.py command [arguments...]", file=sys.stderr)
        return 2

    child = None
    received_signal = None
    own_group = os.name == "posix" and not sys.stdin.isatty()

    def forward(signum, _frame):
        nonlocal received_signal
        received_signal = signum
        if child is None:
            return
        try:
            if own_group:
                os.killpg(child.pid, signum)
            elif child.poll() is None:
                if os.name == "posix":
                    child.send_signal(signum)
                else:
                    child.terminate()
        except ProcessLookupError:
            pass

    signals = (signal.SIGINT, signal.SIGTERM)
    if os.name == "posix":
        signals += (signal.SIGHUP,)
    for signum in signals:
        signal.signal(signum, forward)

    with tempfile.TemporaryDirectory(prefix="seareader-run.") as scratch:
        env = dict(os.environ, SEAREADER_SCRATCH=scratch, TMPDIR=scratch,
                   TEMP=scratch, TMP=scratch, PYTHONDONTWRITEBYTECODE="1")
        try:
            child = subprocess.Popen(command, env=env, start_new_session=own_group)
        except FileNotFoundError:
            print(f"Command not found: {command[0]}", file=sys.stderr)
            return 127
        if received_signal is not None:
            forward(received_signal, None)
        status = child.wait()

    if received_signal is not None:
        return 128 + received_signal
    return status if status >= 0 else 128 - status


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
