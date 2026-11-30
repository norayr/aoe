MODULE KernelRedirection;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Sys := LinuxAMD64Syscalls, KernelIO;

TYPE Files* = RECORD input*, output*: ADDRESS; append*: BOOLEAN END;

(* Only called in the process about to run the command. An open may return
   the destination itself when the inherited standard descriptor was closed. *)
PROCEDURE Route(path: ADDRESS; destination: SIGNED32; flags: SIGNED32): BOOLEAN;
VAR fd, res, closed: SIGNED64;
BEGIN
	REPEAT fd := Sys.Call6(257,-100,path,flags,1B6H,0,0) UNTIL fd # -4; (* openat, mode 0666 minus umask *)
	IF fd < 0 THEN RETURN FALSE END;
	IF fd = destination THEN RETURN TRUE END;
	REPEAT res := Sys.Call3(33,fd,destination,0) UNTIL res # -4; (* dup2 *)
	closed := Sys.Call3(3,fd,0,0); RETURN (res = destination) & (closed = 0)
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

END KernelRedirection.
