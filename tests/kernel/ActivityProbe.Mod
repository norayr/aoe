MODULE ActivityProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT ActivityWorkers, KernelInstances, Sys := LinuxAMD64Syscalls;

PROCEDURE Check(): SIGNED64;
VAR a, b: ActivityWorkers.Worker; atid, btid, parent: SIGNED64;
BEGIN
	parent := Sys.Call0(186);
	NEW(a, 17); NEW(b, 91);
	IF (a = NIL) OR (b = NIL) THEN RETURN 1 END;
	atid := a.Release(); btid := b.Release();
	IF (atid <= 0) OR (btid <= 0) OR (atid = btid) OR (atid = parent) OR (btid = parent) THEN RETURN 2 END;
	IF (KernelInstances.Join(a) # 0) OR (KernelInstances.Join(b) # 0) THEN RETURN 3 END;
	IF (a.Result() # 18) OR (b.Result() # 92) THEN RETURN 4 END;
	IF KernelInstances.Join(a) # -22 THEN RETURN 5 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END ActivityProbe.
