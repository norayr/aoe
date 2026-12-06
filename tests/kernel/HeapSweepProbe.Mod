MODULE HeapSweepProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Heaps, Sys := LinuxAMD64Syscalls;

CONST Small = 37; Large = 2*1024*1024+1; Page = 4096;
TYPE Words = ARRAY 2 OF ADDRESS;

PROCEDURE Allocate(bytes: SIGNED64): ADDRESS;
VAR p: ANY;
BEGIN Heaps.NewSys(p,bytes,FALSE); RETURN SYSTEM.VAL(ADDRESS,p) END Allocate;

PROCEDURE Collect(CONST roots: Words; sweep: BOOLEAN): SIGNED64;
VAR first: ADDRESS; count: SIGNED64;
BEGIN
	Heaps.BeginCollection;
	first := ADDRESS OF roots; Heaps.MarkRange(first,first+SIZEOF(Words));
	count := Heaps.Finish(sweep); Heaps.EndCollection; RETURN count
END Collect;

PROCEDURE Mapped(at: ADDRESS): SIGNED64;
VAR vec: UNSIGNED8;
BEGIN RETURN Sys.Call3(27,at DIV Page * Page,Page,ADDRESS OF vec) END Mapped; (* mincore *)

PROCEDURE Check(): SIGNED32;
VAR parent,child,dead,large,reused,value: ADDRESS; roots: Words; byte: UNSIGNED8;
BEGIN
	parent := Allocate(Small); child := Allocate(Small); dead := Allocate(Small); large := Allocate(Large);
	IF (parent = 0) OR (child = 0) OR (dead = 0) OR (large = 0) THEN RETURN 1 END;
	SYSTEM.PUT(parent,child+1); SYSTEM.PUT(child,parent); SYSTEM.PUT(child+8,large+Large-1);
	SYSTEM.PUT(dead,child); SYSTEM.PUT(dead+Small-1,UNSIGNED8(42));
	roots[0] := parent+Small-1; roots[1] := dead+Small; (* last payload byte; then padding *)
	IF Collect(roots,FALSE) # 0 THEN RETURN 2 END;
	IF Collect(roots,TRUE) # 1 THEN RETURN 3 END;
	IF Mapped(large) # 0 THEN RETURN 4 END;
	SYSTEM.GET(child,value); IF value # parent THEN RETURN 5 END;
	reused := Allocate(Small); IF reused # dead THEN RETURN 6 END;
	SYSTEM.GET(reused,value); SYSTEM.GET(reused+Small-1,byte);
	IF (value # 0) OR (byte # 0) THEN RETURN 7 END;
	roots[0] := 0; roots[1] := 0;
	IF Collect(roots,TRUE) # 4 THEN RETURN 8 END;
	IF Mapped(large) # -12 THEN RETURN 9 END;
	IF Collect(roots,TRUE) # 0 THEN RETURN 10 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END HeapSweepProbe.
