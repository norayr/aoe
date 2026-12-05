MODULE SignalProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT F := KernelFutexes, S := KernelSignals, T := KernelThreads, Sys := LinuxAMD64Syscalls;

CONST Marker = 0123456789ABCDEFH;
VAR worker: T.Thread; tid,seenTid: SIGNED64; ready,done,seen: SIGNED32;
	bottom,top: ADDRESS; resumed: SIGNED64; valid: BOOLEAN;

PROCEDURE {C} Handle(signal: SIGNED32; info, context: ADDRESS);
VAR regs: S.Registers;
BEGIN
	S.ReadRegisters(context,regs);
	seenTid := T.CurrentID();
	valid := (signal = S.User2) & (info # 0) & (regs.sp >= bottom) & (regs.sp < top) &
		(regs.bp >= regs.sp) & (regs.bp < top) & (regs.pc # 0) & (regs.r12 = Marker);
	IF F.Exchange(seen,1) # 0 THEN HALT(107) END;
	IF F.WakeOne(seen) # 0 THEN HALT(107) END
END Handle;

PROCEDURE Spin;
CODE
	PUSH R12
	MOV R12, 0123456789ABCDEFH
	MOV DWORD [ready], 1
loop:
	PAUSE
	CMP DWORD [done], 0
	JE loop
	MOV [resumed], R12
	POP R12
END Spin;

PROCEDURE Work(arg: ADDRESS);
BEGIN
	IF ~T.CurrentStack(bottom,top) THEN HALT(107) END;
	tid := T.CurrentID(); Spin;
	IF F.Exchange(done,2) # 1 THEN HALT(107) END
END Work;

PROCEDURE Check(): SIGNED32;
VAR pid: SIGNED64; i: SIGNED32;
BEGIN
	IF (S.Install(0,Handle) # -22) OR (S.Unblock(0) # -22) THEN RETURN 1 END;
	IF (S.Install(S.User2,Handle) # 0) OR (S.Unblock(S.User2) # 0) THEN RETURN 2 END;
	pid := Sys.Call0(39);
	FOR i := 1 TO 32 DO
		ready := 0; done := 0; seen := 0; resumed := 0; valid := FALSE;
		IF T.Start(worker,32768,Work,0) # 0 THEN RETURN 3 END;
		WHILE F.CompareExchange(ready,0,0) = 0 DO END;
		IF S.Send(pid,tid,S.User2) # 0 THEN RETURN 4 END;
		WHILE F.CompareExchange(seen,0,0) = 0 DO IF F.Wait(seen,0) # 0 THEN RETURN 5 END END;
		IF F.Exchange(done,1) # 0 THEN RETURN 6 END;
		IF (T.Join(worker) # 0) OR (done # 2) OR (resumed # Marker) THEN RETURN 7 END;
		IF ~valid OR (seenTid # tid) THEN RETURN 8 END
	END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END SignalProbe.
