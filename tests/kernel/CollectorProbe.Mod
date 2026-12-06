MODULE CollectorProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, C := KernelCollector, T := KernelThreads, F := KernelFutexes, Sys := LinuxAMD64Syscalls;

CONST Large = 2*1024*1024+1; Page = 4096;
(* Separate mappings make the survival tests fail immediately if swept. *)
TYPE Node = POINTER TO RECORD link: Node; value: SIGNED64; tail: ARRAY 65536 OF CHAR END;

VAR global: Node; discardedPage: ADDRESS; thread: T.Thread;
	ready,stop: SIGNED32; good: BOOLEAN;

PROCEDURE Init(arg: ADDRESS);
VAR lost: ANY;
BEGIN
	NEW(global); IF global = NIL THEN HALT(110) END;
	NEW(global.link); IF global.link = NIL THEN HALT(110) END;
	global.link.value := 42;
	SYSTEM.NEW(lost,SIGNED64(Large)); IF lost = NIL THEN HALT(110) END;
	discardedPage := SYSTEM.VAL(ADDRESS,lost) DIV Page
END Init;

PROCEDURE Hold(arg: ADDRESS);
VAR local: Node; round: SIGNED32;
BEGIN
	NEW(local); IF local = NIL THEN HALT(110) END;
	local.value := 73;
	IF C.Collect() # -35 THEN HALT(110) END;
	IF F.Exchange(ready,1) # 0 THEN HALT(110) END;
	round := 0;
	WHILE F.CompareExchange(stop,0,0) = 0 DO
		IF local.value # 73 THEN HALT(110) END;
		INC(round)
	END;
	good := (round > 0) & (local.value = 73)
END Hold;

PROCEDURE Check(): SIGNED32;
VAR stack: Node; vec: UNSIGNED8; i: SIGNED32;
BEGIN
	IF C.Collect() # -38 THEN RETURN 1 END;
	IF C.Enable() # 0 THEN RETURN 2 END;
	IF T.Start(thread,32768,Init,0) # 0 THEN RETURN 3 END;
	IF T.Join(thread) # 0 THEN RETURN 4 END;
	IF Sys.Call3(27,discardedPage*Page,Page,ADDRESS OF vec) # 0 THEN RETURN 5 END;
	NEW(stack); IF stack = NIL THEN RETURN 6 END;
	stack.value := 17;
	IF T.Start(thread,32768,Hold,0) # 0 THEN RETURN 7 END;
	WHILE F.CompareExchange(ready,0,0) = 0 DO END;
	IF C.Collect() < 1 THEN RETURN 8 END;
	IF Sys.Call3(27,discardedPage*Page,Page,ADDRESS OF vec) # -12 THEN RETURN 9 END;
	FOR i := 1 TO 16 DO IF C.Collect() < 0 THEN RETURN 10 END END;
	IF F.Exchange(stop,1) # 0 THEN RETURN 11 END;
	IF (T.Join(thread) # 0) OR ~good THEN RETURN 12 END;
	IF (stack.value # 17) OR (global.link.value # 42) THEN RETURN 13 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END CollectorProbe.
