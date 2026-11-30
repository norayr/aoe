MODULE LinuxAMD64Directories;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST AtCwd = -100; ODirectory = 10000H; ONoFollow = 20000H; ONonblock = 800H;
TYPE Cursor* = RECORD fd: SIGNED64; data: ARRAY 4096 OF CHAR; pos, end: SIGNED32 END;
	Filename* = ARRAY 256 OF CHAR;

PROCEDURE Open*(VAR c: Cursor; CONST path: ARRAY OF CHAR): BOOLEAN;
BEGIN
	REPEAT c.fd := Sys.Call6(257,AtCwd,ADDRESS OF path[0],ODirectory,0,0,0) UNTIL c.fd # -4;
	c.pos := 0; c.end := 0; RETURN c.fd >= 0
END Open;

PROCEDURE Close*(CONST c: Cursor): BOOLEAN;
BEGIN RETURN Sys.Call3(3,c.fd,0,0) = 0 END Close;

(* Next potential regular file. linux_dirent64: reclen at 16, type at 18,
   NUL-terminated name at 19. Some filesystems return DT_UNKNOWN. *)
PROCEDURE Next*(VAR c: Cursor; VAR name: Filename): SIGNED32;
VAR n: SIGNED64; at, size, i: SIGNED32;
BEGIN
	LOOP
		IF c.pos = c.end THEN
			REPEAT n := Sys.Call3(217,c.fd,ADDRESS OF c.data[0],LEN(c.data)) UNTIL n # -4;
			IF n < 0 THEN RETURN -1 ELSIF n = 0 THEN RETURN 0 END;
			c.pos := 0; c.end := SIGNED32(n)
		END;
		at := c.pos; IF c.end-at < 20 THEN RETURN -1 END;
		size := ORD(c.data[at+16])+256*ORD(c.data[at+17]);
		IF (size < 20) OR (size > c.end-at) THEN RETURN -1 END;
		INC(c.pos,size);
		IF (c.data[at+18] = 08X) OR (c.data[at+18] = 0X) THEN
			i := 0;
			WHILE (19+i < size) & (i < LEN(name)) DO
				name[i] := c.data[at+19+i]; IF name[i] = 0X THEN RETURN 1 END; INC(i)
			END;
			RETURN -1
		END
	END
END Next;

(* Recheck the opened descriptor, independently of directory entry type.
   O_NONBLOCK avoids hanging on FIFOs; O_NOFOLLOW skips symbolic links. *)
PROCEDURE OpenRegular*(CONST c: Cursor; CONST name: Filename): SIGNED64;
VAR fd, res: SIGNED64; stat: ARRAY 144 OF CHAR; mode: UNSIGNED32;
BEGIN
	REPEAT fd := Sys.Call6(257,c.fd,ADDRESS OF name[0],ONonblock+ONoFollow,0,0,0) UNTIL fd # -4;
	IF fd < 0 THEN RETURN fd END;
	REPEAT res := Sys.Call3(5,fd,ADDRESS OF stat[0],0) UNTIL res # -4;
	IF res = 0 THEN
		SYSTEM.GET(ADDRESS OF stat[24],mode); IF mode DIV 1000H MOD 16 = 8 THEN RETURN fd END
	END;
	res := Sys.Call3(3,fd,0,0); RETURN -1
END OpenRegular;

END LinuxAMD64Directories.
