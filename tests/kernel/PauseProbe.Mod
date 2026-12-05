MODULE PauseProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, F := KernelFutexes, S := KernelSignals, T := KernelThreads, Sys := LinuxAMD64Syscalls;

TYPE Work = RECORD ready,ticks,stop: SIGNED32 END;
	WorkPtr = POINTER {UNSAFE, UNTRACED} TO Work;

VAR threads: ARRAY 3 OF T.Thread; work: ARRAY 2 OF Work;
	retired: SIGNED32; retiredID: SIGNED64;
	saved: ARRAY 2 OF SIGNED32; seen: SIGNED32; valid: BOOLEAN;

PROCEDURE Spin(VAR ready,ticks,stop: SIGNED32; marker,lowStack: ADDRESS);
CODE
	PUSH R12
	MOV R12, [RBP + marker]
	MOV R11, RSP
	MOV RAX, [RBP + lowStack]
	TEST RAX, RAX
	JZ keepstack
	LEA RSP, [RAX + 256]
keepstack:
	PUSH R12
	MOV RAX, [RBP + ready]
	MOV RCX, [RBP + ticks]
	MOV RDX, [RBP + stop]
	MOV DWORD [RAX], 1
again:
	INC DWORD [RCX]
	PAUSE
	CMP DWORD [RDX], 0
	JE again
	MOV RSP, R11
	POP R12
END Spin;

PROCEDURE Snapshot(arg,bottom,top: ADDRESS; CONST regs: S.Registers);
VAR i: SIGNED32; stacked: ADDRESS;
BEGIN
	IF regs.r12 = ADDRESS OF work[0] THEN i := 0
	ELSIF regs.r12 = ADDRESS OF work[1] THEN i := 1
	ELSE valid := FALSE; RETURN
	END;
	IF (regs.sp < bottom) OR (regs.sp > top-SIZEOF(ADDRESS)) OR (regs.pc = 0) THEN valid := FALSE; RETURN END;
	IF (i = 0) & (regs.sp # bottom+248) THEN valid := FALSE; RETURN END;
	SYSTEM.GET(regs.sp,stacked);
	IF (stacked # regs.r12) OR ((seen DIV LSH(1,i)) MOD 2 # 0) THEN valid := FALSE; RETURN END;
	IF seen = 0 THEN saved[0] := work[0].ticks; saved[1] := work[1].ticks
	ELSIF (saved[0] # work[0].ticks) OR (saved[1] # work[1].ticks) THEN valid := FALSE
	END;
	INC(seen,LSH(1,i))
END Snapshot;

PROCEDURE Worker(arg: ADDRESS);
VAR w: WorkPtr; bottom,top: ADDRESS;
BEGIN
	w := SYSTEM.VAL(WorkPtr,arg);
	IF T.PauseWorkers(Snapshot,0) # -35 THEN HALT(109) END;
	IF ~T.CurrentStack(bottom,top) THEN HALT(109) END;
	(* Less than one signal frame above the normal stack guard. *)
	IF arg # ADDRESS OF work[0] THEN bottom := 0 END;
	Spin(w.ready,w.ticks,w.stop,arg,bottom)
END Worker;

PROCEDURE ExitSoon(arg: ADDRESS);
BEGIN
	retiredID := T.CurrentID(); IF F.Exchange(retired,1) # 0 THEN HALT(109) END
END ExitSoon;

PROCEDURE CheckBounds(arg,bottom,top: ADDRESS; CONST regs: S.Registers);
BEGIN
	valid := valid & (regs.sp >= bottom) & (regs.sp <= top) & (regs.pc # 0);
	INC(seen)
END CheckBounds;

PROCEDURE Check(): SIGNED32;
VAR i,round: SIGNED32; pid: SIGNED64;
BEGIN
	IF T.PauseWorkers(Snapshot,0) # -38 THEN RETURN 1 END;
	IF T.EnablePause() # 0 THEN RETURN 2 END;
	IF T.PauseWorkers(NIL,0) # -22 THEN RETURN 3 END;
	FOR i := 0 TO 1 DO
		IF T.Start(threads[i],32768,Worker,ADDRESS OF work[i]) # 0 THEN RETURN 4 END;
		WHILE F.CompareExchange(work[i].ready,0,0) = 0 DO END
	END;
	IF T.Start(threads[2],32768,ExitSoon,0) # 0 THEN RETURN 5 END;
	WHILE F.CompareExchange(retired,0,0) = 0 DO END;
	(* Keep the exited worker's descriptor registered until after the walks. *)
	pid := Sys.Call0(39);
	WHILE S.Send(pid,retiredID,0) = 0 DO END;
	FOR round := 1 TO 32 DO
		seen := 0; valid := TRUE;
		IF (T.PauseWorkers(Snapshot,0) # 0) OR ~valid OR (seen # 3) THEN RETURN 6 END;
		FOR i := 0 TO 1 DO WHILE F.CompareExchange(work[i].ticks,0,0) = saved[i] DO END END
	END;
	FOR i := 0 TO 1 DO IF F.Exchange(work[i].stop,1) # 0 THEN RETURN 7 END END;
	FOR i := 0 TO 2 DO IF T.Join(threads[i]) # 0 THEN RETURN 8 END END;
	seen := 0; IF (T.PauseWorkers(Snapshot,0) # 0) OR (seen # 0) THEN RETURN 9 END;
	(* Race the pause request with the first execution and normal retirement. *)
	FOR round := 1 TO 64 DO
		retired := 0; seen := 0; valid := TRUE;
		IF T.Start(threads[2],32768,ExitSoon,0) # 0 THEN RETURN 10 END;
		IF (T.PauseWorkers(CheckBounds,0) # 0) OR ~valid OR (seen > 1) THEN RETURN 11 END;
		IF (T.Join(threads[2]) # 0) OR (retired # 1) THEN RETURN 12 END
	END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END PauseProbe.
