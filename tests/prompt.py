#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Exercise the shared command-editing contract on a real pseudo-terminal."""
import os
import pty
import select
import subprocess
import sys
import termios
import time


def exercise(runner, cwd):
    master, slave = pty.openpty()
    saved = termios.tcgetattr(slave)
    proc = subprocess.Popen([runner], cwd=cwd, stdin=slave, stdout=slave, stderr=slave)
    pending = bytearray()

    def expect(marker):
        until = time.monotonic() + 10
        while marker not in pending:
            if not select.select([master], [], [], max(0, until - time.monotonic()))[0]:
                raise AssertionError((runner, marker, bytes(pending[-500:])))
            pending.extend(os.read(master, 8192))
        end = pending.index(marker) + len(marker)
        seen = bytes(pending[:end])
        del pending[:end]
        return seen

    try:
        expect(b'> ')
        os.write(master, b'Wor\t')
        expect(b'> Words.\x1b[K')
        os.write(master, b'\t')
        # Hosted Shell redraws both inside Complete and after handling Tab.
        # Wait for the choices rather than mistaking a queued redraw for them.
        listed = expect(b'Words.Count') + expect(b'> Words.\x1b[K')
        assert b'Words.Count' in listed and b'Words.Print' in listed, listed
        # Complete in the middle: replace Prx, keep the already-typed operand.
        os.write(master, b'Prx preserved\x1b[H' + b'\x1b[C' * 8 + b'\t')
        expect(b'> Words.Print preserved\x1b[K')
        os.write(master, b'\r')
        expect(b'\npreserved\r')
        expect(b'\n> ')
        os.write(master, b'wrong\x03')
        expect(b'\n> ')
        os.write(master, b'\x04')
        assert proc.wait(timeout=10) == 0
        assert termios.tcgetattr(slave) == saved, 'terminal settings not restored'
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        os.close(slave)
        os.close(master)


if __name__ == '__main__':
    exercise(sys.argv[1], sys.argv[2])
