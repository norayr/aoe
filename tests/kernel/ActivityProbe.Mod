MODULE ActivityProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelInstances, Sys := LinuxAMD64Syscalls;

TYPE Worker = OBJECT
	VAR value: SIGNED32; tid: SIGNED64; ready, released: BOOLEAN;
	PROCEDURE &Init(initial: SIGNED32);
	BEGIN value := initial END Init;
	PROCEDURE Release(): SIGNED64;
	BEGIN {EXCLUSIVE} AWAIT(ready); released := TRUE; RETURN tid END Release;
	PROCEDURE Result(): SIGNED32;
	BEGIN {EXCLUSIVE} RETURN value END Result;
	BEGIN {ACTIVE, EXCLUSIVE}
		tid := Sys.Call0(186); ready := TRUE;
		AWAIT(released); INC(value)
	END Worker;

PROCEDURE Check(): SIGNED64;
VAR a, b: Worker; atid, btid, parent: SIGNED64;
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
