MODULE StackProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, KernelStacks, Sys := LinuxAMD64Syscalls;

VAR stack: KernelStacks.Stack;

PROCEDURE Check(): SIGNED64;
VAR base: ADDRESS; residency, first, last: CHAR; i: SIGNED32;
BEGIN
	IF KernelStacks.Allocate(stack, 0) # -22 THEN RETURN 1 END;
	IF KernelStacks.Allocate(stack, MAX(SIGNED64)) # -22 THEN RETURN 2 END;
	IF KernelStacks.Allocate(stack, KernelStacks.PageSize + 1) # 0 THEN RETURN 3 END;
	base := stack.bottom - KernelStacks.PageSize;
	IF (stack.bottom MOD KernelStacks.PageSize # 0) OR
		(stack.top - stack.bottom # 2*KernelStacks.PageSize) THEN RETURN 4 END;
	IF KernelStacks.Allocate(stack, 1) # -16 THEN RETURN 5 END;
	SYSTEM.PUT(stack.bottom, 41X); SYSTEM.PUT(stack.top-1, 42X);
	SYSTEM.GET(stack.bottom, first); SYSTEM.GET(stack.top-1, last);
	IF (first # 'A') OR (last # 'B') THEN RETURN 6 END;
	(* Same fd and byte count: the usable byte can be written to stdout,
	   while reading the adjacent guard byte for write(2) returns -EFAULT. *)
	IF Sys.Call3(1, 1, stack.bottom, 1) # 1 THEN RETURN 7 END;
	IF Sys.Call3(1, 1, stack.bottom-1, 1) # -14 THEN RETURN 8 END;
	IF KernelStacks.Release(stack) # 0 THEN RETURN 9 END;
	IF (stack.bottom # 0) OR (stack.top # 0) THEN RETURN 10 END;
	(* mincore on each former page must return -ENOMEM (unmapped). *)
	FOR i := 0 TO 2 DO
		IF Sys.Call3(27, base + i*KernelStacks.PageSize, KernelStacks.PageSize, ADDRESS OF residency) # -12 THEN RETURN 11 END
	END;
	IF KernelStacks.Release(stack) # 0 THEN RETURN 12 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED}
	Sys.ExitThread(Check())
END Start;

END StackProbe.
