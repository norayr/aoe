MODULE KernelStreamCopy;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST Read = 0; Write = 1; Interrupted = -4; IoError = -5;

PROCEDURE Copy(input, output: SIGNED32): SIGNED64;
VAR buffer: ARRAY 4096 OF CHAR; count, sent, n: SIGNED64;
BEGIN
	LOOP
		REPEAT count := Sys.Call3(Read, input, ADDRESS OF buffer[0], LEN(buffer)) UNTIL count # Interrupted;
		IF count <= 0 THEN RETURN count END; (* EOF or negative errno *)
		sent := 0;
		WHILE sent < count DO
			REPEAT n := Sys.Call3(Write, output, ADDRESS OF buffer[0] + sent, count - sent) UNTIL n # Interrupted;
			IF n < 0 THEN RETURN n END;
			IF n = 0 THEN RETURN IoError END;
			INC(sent, n)
		END
	END
END Copy;

(* Borrows blocking descriptors; the caller keeps them open until join. *)
TYPE Worker* = OBJECT
	VAR input, output: SIGNED32; result-: SIGNED64;
	PROCEDURE &Init*(source, destination: SIGNED32);
	BEGIN input := source; output := destination END Init;
	BEGIN {ACTIVE} result := Copy(input, output)
	END Worker;

END KernelStreamCopy.
