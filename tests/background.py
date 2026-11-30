#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""A blocked job must not hold up the next line, but wait must join it."""
import errno
import os
import select
import signal
import subprocess
import sys
import time


def exercise(runner):
    os.mkfifo('job-input')
    with open('job-marker', 'wb') as marker:
        marker.write(b'ready\n')
    proc = subprocess.Popen([runner], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                            start_new_session=True)
    fd = None
    try:
        proc.stdin.write(b'KernelCopy.Run <job-input | KernelCopy.Run >job-output &\n'
                         b'KernelCopy.Run job-marker\n')
        proc.stdin.flush()
        assert select.select([proc.stdout], [], [], 10)[0], 'background job blocked batch input'
        assert proc.stdout.readline() == b'ready\n'
        proc.stdin.write(b'wait\nKernelCopy.Run job-output\n')
        proc.stdin.flush()
        assert not select.select([proc.stdout], [], [], 0.2)[0], 'wait returned before the job finished'
        until = time.monotonic() + 10
        while fd is None:
            try:
                fd = os.open('job-input', os.O_WRONLY | os.O_NONBLOCK)
            except OSError as error:
                if error.errno != errno.ENXIO or time.monotonic() > until:
                    raise
                time.sleep(0.01)
        os.write(fd, b'completed\0job\n')
        os.close(fd)
        fd = None
        output, _ = proc.communicate(timeout=10)
        assert proc.returncode == 0 and output == b'completed\0job\n', (proc.returncode, output)
    finally:
        if fd is not None:
            os.close(fd)
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGKILL)
            proc.wait()


if __name__ == '__main__':
    exercise(sys.argv[1])
