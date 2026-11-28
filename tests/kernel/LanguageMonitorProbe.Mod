MODULE LanguageMonitorProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelThreads, Sys := LinuxAMD64Syscalls;

VAR thread: KernelThreads.Thread; ready: BOOLEAN; value, observed: SIGNED32;

PROCEDURE Worker(arg: ADDRESS);
VAR wanted: SIGNED32;
BEGIN {EXCLUSIVE}
	wanted := SIGNED32(arg); ready := TRUE;
	AWAIT(value = wanted);
	observed := wanted
END Worker;

PROCEDURE Publish;
BEGIN {EXCLUSIVE} AWAIT(ready); value := 42 END Publish;

PROCEDURE Read(): SIGNED32;
BEGIN {EXCLUSIVE} RETURN observed END Read;

PROCEDURE Check(): SIGNED64;
BEGIN
	IF KernelThreads.Start(thread, 32768, Worker, 42) # 0 THEN RETURN 1 END;
	Publish;
	IF Read() # 42 THEN RETURN 2 END;
	RETURN KernelThreads.Join(thread)
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END LanguageMonitorProbe.
