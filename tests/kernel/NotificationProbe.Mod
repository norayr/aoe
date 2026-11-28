MODULE NotificationProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT N := KernelNotifications, KernelThreads, Sys := LinuxAMD64Syscalls;

CONST Rounds = 4096;
VAR request, reply: N.Notification; worker: KernelThreads.Thread;
	input, output: SIGNED32;

PROCEDURE Respond(arg: ADDRESS);
VAR i: SIGNED32;
BEGIN
	FOR i := 1 TO Rounds DO
		IF N.Wait(request) # 0 THEN RETURN END;
		output := input;
		IF N.Signal(reply) # 0 THEN RETURN END
	END
END Respond;

PROCEDURE Check(): SIGNED64;
VAR i: SIGNED32;
BEGIN
	IF N.TryTake(request) THEN RETURN 1 END;
	(* Publish twice before the receiver even exists. Its first wait must
	   consume one pending notification, not block or count two requests. *)
	input := 1;
	IF (N.Signal(request) # 0) OR (N.Signal(request) # 0) THEN RETURN 2 END;
	IF KernelThreads.Start(worker, 32768, Respond, 0) # 0 THEN RETURN 3 END;
	FOR i := 1 TO Rounds DO
		IF (N.Wait(reply) # 0) OR (output # i) THEN RETURN 4 END;
		IF i < Rounds THEN
			input := i+1;
			IF N.Signal(request) # 0 THEN RETURN 5 END
		END
	END;
	IF KernelThreads.Join(worker) # 0 THEN RETURN 6 END;
	IF N.TryTake(request) OR N.TryTake(reply) THEN RETURN 7 END;
	RETURN 0
END Check;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Check()) END Start;

END NotificationProbe.
