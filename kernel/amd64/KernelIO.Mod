MODULE KernelIO;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST Interrupted = -4;
TYPE Vector = RECORD base: ADDRESS; count: SIGNED64 END;

(* Blocking descriptors. Read returns the byte count, zero on EOF, or -errno. *)
PROCEDURE Read*(fd: SIGNED32; VAR buffer: ARRAY OF CHAR): SIGNED64;
VAR n: SIGNED64;
BEGIN
	IF LEN(buffer) = 0 THEN RETURN 0 END;
	REPEAT n := Sys.Call3(0, fd, ADDRESS OF buffer[0], LEN(buffer)) UNTIL n # Interrupted;
	RETURN n
END Read;

PROCEDURE WriteRange*(fd: SIGNED32; CONST buffer: ARRAY OF CHAR; offset, count: SIGNED64): SIGNED64;
VAR pos, n: SIGNED64;
BEGIN
	IF (offset < 0) OR (offset > LEN(buffer)) OR (count < 0) OR (count > LEN(buffer)-offset) THEN RETURN -22 END;
	pos := 0;
	WHILE pos < count DO
		REPEAT n := Sys.Call3(1, fd, ADDRESS OF buffer[offset+pos], count-pos) UNTIL n # Interrupted;
		IF n < 0 THEN RETURN n END;
		IF n = 0 THEN RETURN -5 END;
		INC(pos, n)
	END;
	RETURN 0
END WriteRange;

PROCEDURE WriteAll*(fd: SIGNED32; CONST buffer: ARRAY OF CHAR; count: SIGNED64): SIGNED64;
BEGIN RETURN WriteRange(fd,buffer,0,count)
END WriteAll;

PROCEDURE WriteLine*(fd: SIGNED32; CONST message: ARRAY OF CHAR): SIGNED64;
VAR res,n: SIGNED64; lf: ARRAY 1 OF CHAR; vec: ARRAY 2 OF Vector;
BEGIN
	n := 0; WHILE (n < LEN(message)) & (message[n] # 0X) DO INC(n) END;
	lf[0] := 0AX;
	IF n > 0 THEN
		(* Keep text and newline in one kernel write for short lines; two
		   writes can interleave with another stage of a shell pipeline. *)
		vec[0].base := ADDRESS OF message[0]; vec[0].count := n;
		vec[1].base := ADDRESS OF lf[0]; vec[1].count := 1;
		REPEAT res := Sys.Call3(20,fd,ADDRESS OF vec,2) UNTIL res # Interrupted; (* writev *)
		IF res < 0 THEN RETURN res ELSIF res > n THEN RETURN 0 ELSIF res = 0 THEN RETURN -5 END;
		IF res < n THEN res := WriteRange(fd,message,res,n-res); IF res # 0 THEN RETURN res END END
	END;
	RETURN WriteAll(fd,lf,1)
END WriteLine;

PROCEDURE ErrorLine*(CONST message: ARRAY OF CHAR);
VAR ignored: SIGNED64;
BEGIN ignored := WriteLine(2, message)
END ErrorLine;

END KernelIO.
