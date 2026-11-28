MODULE ThreadProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, KernelThreads, Sys := LinuxAMD64Syscalls;

TYPE Report = RECORD pid, tid: SIGNED64 END;
VAR threads: ARRAY 2 OF KernelThreads.Thread; reports: ARRAY 2 OF Report;

PROCEDURE Identify(arg: ADDRESS);
VAR report: Report;
BEGIN
	report.pid := Sys.Call0(39); report.tid := Sys.Call0(186);
	SYSTEM.MOVE(ADDRESS OF report, arg, SIZEOF(Report))
END Identify;

PROCEDURE Check(): SIGNED64;
VAR i, round: SIGNED32; pid, parent: SIGNED64;
BEGIN
	pid := Sys.Call0(39); parent := Sys.Call0(186);
	IF KernelThreads.Join(threads[0]) # -22 THEN RETURN 1 END;
	FOR round := 1 TO 32 DO
		FOR i := 0 TO 1 DO
			reports[i].tid := 0;
			IF KernelThreads.Start(threads[i], 32768, Identify, ADDRESS OF reports[i]) # 0 THEN RETURN 2 END;
			IF KernelThreads.Start(threads[i], 32768, Identify, ADDRESS OF reports[i]) # -16 THEN RETURN 3 END
		END;
		FOR i := 1 TO 0 BY -1 DO
			IF KernelThreads.Join(threads[i]) # 0 THEN RETURN 4 END;
			IF (reports[i].pid # pid) OR (reports[i].tid <= 0) OR (reports[i].tid = parent) THEN RETURN 5 END
		END
	END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END ThreadProbe.
