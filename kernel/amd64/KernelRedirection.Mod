MODULE KernelRedirection;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Sys := LinuxAMD64Syscalls, KernelIO;

TYPE Files* = RECORD input*, output*: ADDRESS; append*: BOOLEAN END;
	Saved* = RECORD fds: ARRAY 2 OF SIGNED64 END;

PROCEDURE Duplicate(fd,destination: SIGNED64): BOOLEAN;
VAR res: SIGNED64;
BEGIN REPEAT res := Sys.Call3(33,fd,destination,0) UNTIL res # -4; RETURN res = destination END Duplicate;

(* Only called in the process about to run the command. An open may return
   the destination itself when the inherited standard descriptor was closed. *)
PROCEDURE Route(path: ADDRESS; destination: SIGNED32; flags: SIGNED32): BOOLEAN;
VAR fd, closed: SIGNED64; ok: BOOLEAN;
BEGIN
	REPEAT fd := Sys.Call6(257,-100,path,flags,1B6H,0,0) UNTIL fd # -4; (* openat, mode 0666 minus umask *)
	IF fd < 0 THEN RETURN FALSE END;
	IF fd = destination THEN RETURN TRUE END;
	ok := Duplicate(fd,destination); closed := Sys.Call3(3,fd,0,0); RETURN ok & (closed = 0)
END Route;

PROCEDURE Apply*(CONST files: Files): BOOLEAN;
VAR flags: SIGNED32;
BEGIN
	IF (files.input # 0) & ~Route(files.input,0,0) THEN KernelIO.ErrorLine("kernelcli: cannot redirect input"); RETURN FALSE END;
	IF files.output # 0 THEN
		flags := 41H; (* O_WRONLY | O_CREAT *)
		IF files.append THEN INC(flags,400H) ELSE INC(flags,200H) END; (* O_APPEND or O_TRUNC *)
		IF ~Route(files.output,1,flags) THEN KernelIO.ErrorLine("kernelcli: cannot redirect output"); RETURN FALSE END
	END;
	RETURN TRUE
END Apply;

(* Only nested shells need temporary parent-side redirection. Backups must
   not occupy a closed stdin/stdout, and must not survive the nested scope. *)
PROCEDURE Restore*(CONST saved: Saved): BOOLEAN;
VAR i: SIGNED32; fd, res: SIGNED64; ok: BOOLEAN;
BEGIN
	ok := TRUE;
	FOR i := 0 TO LEN(saved.fds)-1 DO
		fd := saved.fds[i];
		IF fd >= 0 THEN
			IF ~Duplicate(fd,i) THEN ok := FALSE END;
			res := Sys.Call3(3,fd,0,0); IF res # 0 THEN ok := FALSE END
		ELSIF fd = -9 THEN
			res := Sys.Call3(3,i,0,0); IF (res # 0) & (res # -9) THEN ok := FALSE END
		END
	END;
	RETURN ok
END Restore;

PROCEDURE Begin*(CONST files: Files; VAR saved: Saved): BOOLEAN;
VAR i: SIGNED32; fd: SIGNED64; ignored: BOOLEAN;
BEGIN
	FOR i := 0 TO LEN(saved.fds)-1 DO saved.fds[i] := -1 END;
	FOR i := 0 TO LEN(saved.fds)-1 DO
		IF ((i = 0) & (files.input # 0)) OR ((i = 1) & (files.output # 0)) THEN
			REPEAT fd := Sys.Call3(72,i,0,3) UNTIL fd # -4; (* F_DUPFD *)
			IF (fd < 0) & (fd # -9) THEN
				ignored := Restore(saved); KernelIO.ErrorLine("kernelcli: cannot save shell descriptors"); RETURN FALSE
			END;
			saved.fds[i] := fd
		END
	END;
	IF ~Apply(files) THEN ignored := Restore(saved); RETURN FALSE END;
	RETURN TRUE
END Begin;

END KernelRedirection.
