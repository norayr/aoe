MODULE InstanceProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT N := KernelNotifications, KernelThreads, Sys := LinuxAMD64Syscalls;

VAR holding, proceed: N.Notification;

TYPE Cell = OBJECT
	VAR value: SIGNED32;
	PROCEDURE &Init(initial: SIGNED32);
	BEGIN value := initial END Init;
	PROCEDURE HoldAndWait(wanted: SIGNED32);
	BEGIN {EXCLUSIVE}
		IF N.Signal(holding) # 0 THEN HALT(100) END;
		IF N.Wait(proceed) # 0 THEN HALT(101) END;
		AWAIT(value = wanted); INC(value)
	END HoldAndWait;
	PROCEDURE Set(x: SIGNED32);
	BEGIN {EXCLUSIVE} value := x END Set;
	PROCEDURE Get(): SIGNED32;
	BEGIN {EXCLUSIVE} RETURN value END Get;
END Cell;

VAR first, second: Cell; thread: KernelThreads.Thread;

PROCEDURE Worker(arg: ADDRESS);
BEGIN first.HoldAndWait(17) END Worker;

PROCEDURE Check(): SIGNED64;
BEGIN
	NEW(first, 5); NEW(second, 9);
	IF (first = NIL) OR (second = NIL) THEN RETURN 1 END;
	IF (first.Get() # 5) OR (second.Get() # 9) THEN RETURN 2 END;
	IF KernelThreads.Start(thread, 32768, Worker, 0) # 0 THEN RETURN 3 END;
	IF N.Wait(holding) # 0 THEN RETURN 4 END;
	(* first is still locked: using a type-wide monitor would deadlock here. *)
	second.Set(33);
	IF N.Signal(proceed) # 0 THEN RETURN 5 END;
	first.Set(17);
	IF KernelThreads.Join(thread) # 0 THEN RETURN 6 END;
	IF (first.Get() # 18) OR (second.Get() # 33) THEN RETURN 7 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END InstanceProbe.
