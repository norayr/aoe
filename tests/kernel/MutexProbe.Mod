MODULE MutexProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelThreads, KernelMutexes, Sys := LinuxAMD64Syscalls;

CONST Workers = 8; Iterations = 2000;
VAR threads: ARRAY Workers OF KernelThreads.Thread; mutex: KernelMutexes.Mutex;
	count: SIGNED32;

PROCEDURE Increment(arg: ADDRESS);
VAR i: SIGNED32;
BEGIN
	FOR i := 1 TO Iterations DO
		IF KernelMutexes.Lock(mutex) # 0 THEN RETURN END;
		INC(count);
		IF KernelMutexes.Unlock(mutex) # 0 THEN RETURN END
	END
END Increment;

PROCEDURE Check(): SIGNED64;
VAR i: SIGNED32;
BEGIN
	IF ~KernelMutexes.TryLock(mutex) THEN RETURN 1 END;
	IF KernelMutexes.TryLock(mutex) THEN RETURN 2 END;
	FOR i := 0 TO Workers-1 DO
		IF KernelThreads.Start(threads[i], 32768, Increment, 0) # 0 THEN RETURN 3 END
	END;
	IF KernelMutexes.Unlock(mutex) # 0 THEN RETURN 4 END;
	FOR i := 0 TO Workers-1 DO
		IF KernelThreads.Join(threads[i]) # 0 THEN RETURN 5 END
	END;
	IF count # Workers * Iterations THEN RETURN 6 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END MutexProbe.
