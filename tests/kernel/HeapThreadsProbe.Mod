MODULE HeapThreadsProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Heaps, T := KernelThreads, Sys := LinuxAMD64Syscalls;

CONST Blocks = 8192; Bytes = 37; Workers = 4;
TYPE Work = RECORD id: SIGNED64; failed: BOOLEAN; blocks: ARRAY Blocks OF ADDRESS END;
	WorkPtr = POINTER {UNSAFE, UNTRACED} TO Work;
VAR threads: ARRAY Workers OF T.Thread; work: ARRAY Workers OF Work;

PROCEDURE Allocate(arg: ADDRESS);
VAR w: WorkPtr; i: SIGNED32; p: ANY; base: ADDRESS; first,last: SIGNED64;
BEGIN
	w := SYSTEM.VAL(WorkPtr,arg);
	FOR i := 0 TO Blocks-1 DO
		SYSTEM.NEW(p,SIGNED64(Bytes)); base := SYSTEM.VAL(ADDRESS,p);
		IF (base = 0) OR (base MOD 16 # 0) THEN w.failed := TRUE; RETURN END;
		SYSTEM.GET(base,first); SYSTEM.GET(base+Bytes-8,last);
		IF (first # 0) OR (last # 0) THEN w.failed := TRUE; RETURN END;
		first := w.id*Blocks+i+1;
		SYSTEM.PUT(base,first); SYSTEM.PUT(base+Bytes-8,-first);
		w.blocks[i] := base
	END
END Allocate;

PROCEDURE Check(): SIGNED32;
CONST Large = 2*1024*1024+1;
VAR i,j: SIGNED32; p: ANY; base: ADDRESS; first,last: SIGNED64; ch: CHAR; packed: BOOLEAN;
BEGIN
	FOR i := 0 TO Workers-1 DO
		work[i].id := i;
		IF T.Start(threads[i],32768,Allocate,ADDRESS OF work[i]) # 0 THEN RETURN 1 END
	END;
	FOR i := 0 TO Workers-1 DO
		IF (T.Join(threads[i]) # 0) OR work[i].failed THEN RETURN 2 END
	END;
	packed := FALSE;
	FOR i := 0 TO Workers-1 DO
		FOR j := 0 TO Blocks-1 DO
			base := work[i].blocks[j];
			SYSTEM.GET(base,first); SYSTEM.GET(base+Bytes-8,last);
			IF (first # i*Blocks+j+1) OR (last # -first) THEN RETURN 3 END;
			IF (j > 0) & (work[i].blocks[j-1] DIV 4096 = base DIV 4096) THEN packed := TRUE END
		END
	END;
	IF ~packed THEN RETURN 4 END;
	Heaps.NewSys(p,Large,FALSE); IF p = NIL THEN RETURN 5 END;
	base := SYSTEM.VAL(ADDRESS,p); SYSTEM.GET(base+Large-1,ch);
	IF ch # 0X THEN RETURN 6 END;
	SYSTEM.PUT(base+Large-1,CHR(42)); SYSTEM.GET(base+Large-1,ch);
	IF ch # CHR(42) THEN RETURN 7 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END HeapThreadsProbe.
