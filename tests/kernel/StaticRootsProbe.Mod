MODULE StaticRootsProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Roots := KernelStaticRoots, Sys := LinuxAMD64Syscalls;

VAR globals: ARRAY 513 OF ADDRESS;

PROCEDURE Check(): SIGNED32;
TYPE CheckProc = PROCEDURE(): SIGNED32;
VAR first,limit,top,here,entry,argc: ADDRESS; proc: CheckProc;
BEGIN
	top := Args.EntryStackTop(); here := ADDRESS OF first;
	IF (top <= here) OR (top MOD 16 # 0) THEN RETURN 1 END;
	SYSTEM.GET(top,argc); IF argc # Args.count THEN RETURN 2 END;
	IF ~Roots.Writable(first,limit) OR (first <= 0) OR (first >= limit) THEN RETURN 3 END;
	IF (first > ADDRESS OF globals[0]) OR (limit <= ADDRESS OF globals[512]) THEN RETURN 4 END;
	proc := Check; entry := SYSTEM.VAL(ADDRESS,proc);
	IF ((first <= entry) & (entry < limit)) OR ((first <= here) & (here < limit)) THEN RETURN 5 END;
	globals[512] := here;
	IF Args.AuxValue(-1) # 0 THEN RETURN 6 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END StaticRootsProbe.
