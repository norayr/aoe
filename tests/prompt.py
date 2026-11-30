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
        # History returns to the unsent draft when we move past the newest entry.
        os.write(master, b'Words.Print draft\x1b[A')
        expect(b'> Words.Print preserved\x1b[K')
        os.write(master, b'\x1b[B\r')
        expect(b'\ndraft\r')
        expect(b'\n> ')
        # Keep the symlink's spelling and leave the directory quote open until
        # the file itself is completed. This needs no libc in kernelcli.
        os.write(master, b'Words.Print nav-l\t')
        expect(b'> Words.Print "nav-link dir/\x1b[K')
        os.write(master, b'uni\t')
        expect(b'> Words.Print "nav-link dir/unique file"\x1b[K')
        os.write(master, b'\x03')
        expect(b'\n> ')
        # Complete an adjacent redirection, then execute another command on
        # the same terminal. Prompt and command output must not leak to file.
        os.write(master, b'Words.Print redirected>nav-l\tuni\t')
        expect(b'> Words.Print redirected>"nav-link dir/unique file"\x1b[K')
        os.write(master, b'\r')
        expect(b'\n> ')
        with open(os.path.join(cwd, 'nav-target', 'unique file'), 'rb') as result:
            assert result.read().splitlines() == [b'redirected']
        os.write(master, b'Words.Print visible\r')
        expect(b'\nvisible\r')
        expect(b'\n> ')
        # Count with no operands emits nothing. A writer whose consumer exits
        # without reading can correctly fail with a broken pipe instead.
        os.write(master, b'Words.Count | Wor\tPr\t')
        expect(b'> Words.Count | Words.Print\x1b[K')
        os.write(master, b' second\r')
        expect(b'\nsecond\r')
        expect(b'\n> ')
        os.write(master, b'alias zzquick=Words.Print from-alias\r')
        expect(b'\n> ')
        os.write(master, b'zzq\t')
        expect(b'> zzquick\x1b[K')
        os.write(master, b'\r')
        expect(b'\nfrom-alias\r')
        expect(b'\n> ')
        os.write(master, b'Shell.Start\r')
        expect(b'\n> ')
        os.write(master, b'Words.Print nested\r')
        expect(b'\nnested\r')
        expect(b'\n> ')
        os.write(master, b'exit\r')
        expect(b'\n> ')
        os.write(master, b'Words.Print outer\r')
        expect(b'\nouter\r')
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
