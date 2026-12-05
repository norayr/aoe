MODULE ThreadProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, KernelThreads, Sys := LinuxAMD64Syscalls;

TYPE ThreadPtr = POINTER {UNSAFE, UNTRACED} TO KernelThreads.Thread;
	Report = RECORD pid,tid: SIGNED64; worker: ThreadPtr; valid: BOOLEAN END;
	Ranges = RECORD count,matches: SIGNED32; here: ADDRESS; invalid: BOOLEAN END;
	RangesPtr = POINTER {UNSAFE, UNTRACED} TO Ranges;
VAR threads: ARRAY 2 OF KernelThreads.Thread; reports: ARRAY 2 OF Report;

PROCEDURE CountRange(arg,bottom,top: ADDRESS);
VAR r: RangesPtr;
BEGIN
	r := SYSTEM.VAL(RangesPtr,arg); INC(r.count);
	IF (bottom <= r.here) & (r.here < top) THEN INC(r.matches) END;
	IF (bottom <= 0) OR (top-bottom # 32768) THEN r.invalid := TRUE END
END CountRange;

PROCEDURE ReadRanges(here: ADDRESS; VAR r: Ranges);
BEGIN
	r.count := 0; r.matches := 0; r.invalid := FALSE; r.here := here;
	KernelThreads.VisitStacks(CountRange,ADDRESS OF r)
END ReadRanges;

PROCEDURE Identify(arg: ADDRESS);
VAR report: Report; bottom,top, here: ADDRESS; r: Ranges;
BEGIN
	SYSTEM.MOVE(arg, ADDRESS OF report, SIZEOF(Report));
	report.pid := Sys.Call0(39); report.tid := KernelThreads.CurrentID(); here := ADDRESS OF report;
	report.valid := KernelThreads.CurrentStack(bottom,top) & (bottom <= here) & (here < top) &
		(top-bottom = 32768) & (report.tid = Sys.Call0(186)) & (KernelThreads.Join(report.worker^) = -35);
	ReadRanges(here,r); report.valid := report.valid & (r.matches = 1) & ~r.invalid;
	SYSTEM.MOVE(ADDRESS OF report, arg, SIZEOF(Report))
END Identify;

PROCEDURE Check(): SIGNED64;
VAR i, round: SIGNED32; pid,parent: SIGNED64; bottom,top: ADDRESS; r: Ranges;
BEGIN
	pid := Sys.Call0(39); parent := KernelThreads.CurrentID();
	IF (parent # Sys.Call0(186)) OR KernelThreads.CurrentStack(bottom,top) OR (bottom # 0) OR (top # 0) THEN RETURN 6 END;
	IF KernelThreads.Join(threads[0]) # -22 THEN RETURN 1 END;
	IF KernelThreads.Start(threads[0],0,Identify,0) # -22 THEN RETURN 8 END;
	ReadRanges(0,r); IF r.count # 0 THEN RETURN 9 END;
	FOR round := 1 TO 32 DO
		FOR i := 0 TO 1 DO
			reports[i].tid := 0; reports[i].worker := SYSTEM.VAL(ThreadPtr,ADDRESS OF threads[i]); reports[i].valid := FALSE;
			IF KernelThreads.Start(threads[i], 32768, Identify, ADDRESS OF reports[i]) # 0 THEN RETURN 2 END;
			IF KernelThreads.Start(threads[i], 32768, Identify, ADDRESS OF reports[i]) # -16 THEN RETURN 3 END
		END;
		ReadRanges(0,r); IF (r.count # 2) OR r.invalid THEN RETURN 10 END;
		FOR i := 0 TO 1 DO
			IF KernelThreads.Join(threads[i]) # 0 THEN RETURN 4 END;
			IF (reports[i].pid # pid) OR (reports[i].tid <= 0) OR (reports[i].tid = parent) THEN RETURN 5 END;
			IF ~reports[i].valid THEN RETURN 7 END;
			ReadRanges(0,r); IF (r.count # 1-i) OR r.invalid THEN RETURN 11 END
		END
	END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END ThreadProbe.
