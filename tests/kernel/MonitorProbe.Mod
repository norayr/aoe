MODULE MonitorProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT M := KernelMonitors, KernelThreads, Sys := LinuxAMD64Syscalls;

CONST Workers = 4; Rounds = 128;
VAR monitor: M.Monitor; threads: ARRAY Workers OF KernelThreads.Thread;
	ready, turn, done: SIGNED32;

PROCEDURE Registered(count: ADDRESS): BOOLEAN;
BEGIN RETURN ready = count END Registered;

PROCEDURE MyTurn(id: ADDRESS): BOOLEAN;
BEGIN RETURN turn = id END MyTurn;

PROCEDURE Worker(id: ADDRESS);
VAR round: SIGNED32;
BEGIN
	M.Enter(monitor); INC(ready);
	FOR round := 1 TO Rounds DO
		M.WaitUntil(monitor, MyTurn, id);
		IF turn # id THEN HALT(100) END;
		turn := 0; INC(done)
	END;
	M.Leave(monitor)
END Worker;

PROCEDURE Check(): SIGNED64;
VAR id, round, expected: SIGNED32;
BEGIN
	M.Enter(monitor); M.WaitUntil(monitor, Registered, 0);
	FOR id := 1 TO Workers DO
		IF KernelThreads.Start(threads[id-1], 32768, Worker, id) # 0 THEN RETURN 1 END;
		M.WaitUntil(monitor, Registered, id)
	END;
	expected := 0;
	FOR round := 1 TO Rounds DO
		(* Reverse registration order so a false head predicate cannot block
		   a later eligible worker. Re-enter immediately to compete with it. *)
		FOR id := Workers TO 1 BY -1 DO
			turn := id; M.Leave(monitor); M.Enter(monitor); INC(expected);
			IF (turn # 0) OR (done # expected) THEN RETURN 2 END
		END
	END;
	M.Leave(monitor);
	FOR id := 0 TO Workers-1 DO IF KernelThreads.Join(threads[id]) # 0 THEN RETURN 3 END END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END MonitorProbe.
