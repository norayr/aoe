MODULE KernelShellFiles;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, IO := KernelIO, Sys := LinuxAMD64Syscalls;

TYPE Reader* = RECORD fd: SIGNED64; buffer: ARRAY 4096 OF CHAR; pos,used: SIGNED32; skipLF: BOOLEAN END;

PROCEDURE Open*(VAR r: Reader; path: ADDRESS): SIGNED64;
VAR moved, ignored: SIGNED64;
BEGIN
	REPEAT r.fd := Sys.Call6(257,-100,path,0,0,0,0) UNTIL r.fd # -4;
	IF (r.fd >= 0) & (r.fd < 3) THEN
		REPEAT moved := Sys.Call3(72,r.fd,0,3) UNTIL moved # -4;
		ignored := Sys.Call3(3,r.fd,0,0); r.fd := moved
	END;
	r.pos := 0; r.used := 0; r.skipLF := FALSE; RETURN r.fd
END Open;

PROCEDURE Close*(CONST r: Reader): BOOLEAN;
BEGIN RETURN Sys.Call3(3,r.fd,0,0) = 0 END Close;

(* 1 = byte (including NUL), 0 = EOF, -1 = I/O error. *)
PROCEDURE Byte*(VAR r: Reader; VAR ch: CHAR): SIGNED32;
VAR n: SIGNED64;
BEGIN
	IF r.pos = r.used THEN
		n := IO.Read(SIGNED32(r.fd),r.buffer);
		IF n < 0 THEN RETURN -1 ELSIF n = 0 THEN RETURN 0 END;
		r.pos := 0; r.used := SIGNED32(n)
	END;
	ch := r.buffer[r.pos]; INC(r.pos); RETURN 1
END Byte;

(* 1 = line, 0 = EOF, -1 = I/O error, -2 = invalid line. Files have a
   descriptor separate from command stdin and may safely be read ahead. *)
PROCEDURE Line*(VAR r: Reader; VAR line: ARRAY OF CHAR): SIGNED32;
VAR len,state: SIGNED32; ch: CHAR;
BEGIN
	len := 0;
	LOOP
		state := Byte(r,ch);
		IF state < 0 THEN RETURN state END;
		IF state = 0 THEN IF len = 0 THEN RETURN 0 END; EXIT END;
		IF ~r.skipLF OR (ch # 0AX) THEN
			r.skipLF := ch = 0DX;
			IF (ch = 0AX) OR (ch = 0DX) THEN EXIT END;
			IF (ch = 0X) OR (len = LEN(line)-1) THEN RETURN -2 END;
			line[len] := ch; INC(len)
		ELSE r.skipLF := FALSE END
	END;
	line[len] := 0X; RETURN 1
END Line;

END KernelShellFiles.
