MODULE KernelObjectPaths;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Names := KernelCommandNames, Sys := LinuxAMD64Syscalls;

TYPE Path* = ARRAY 4096 OF CHAR;
VAR installed-: Path;

(* Optional procfs lookup. A bare kernelcli or a system without procfs still
   uses local objects; symlinks to an installed executable resolve correctly. *)
PROCEDURE Init*;
VAR executable: Path; n: SIGNED64; at,i: SIGNED32;
	PROCEDURE Readlink(CONST path: ARRAY OF CHAR): SIGNED64;
	BEGIN RETURN Sys.Call6(267,-100,ADDRESS OF path[0],ADDRESS OF executable[0],LEN(executable),0,0) END Readlink;
	PROCEDURE Set(CONST binaryDir, objectDir: ARRAY OF CHAR);
	BEGIN
		DEC(at,SIGNED32(LEN(binaryDir)-1));
		IF (at < 0) OR ~Args.Matches(ADDRESS OF executable[at],binaryDir) OR (at+1+LEN(objectDir) > LEN(installed)) THEN RETURN END;
		FOR i := 0 TO at-1 DO installed[i] := executable[i] END;
		installed[at] := '/';
		FOR i := 0 TO SIGNED32(LEN(objectDir)-1) DO installed[at+1+i] := objectDir[i] END
	END Set;
BEGIN
	installed[0] := 0X;
	REPEAT n := Readlink("/proc/self/exe") UNTIL n # -4;
	IF (n <= 0) OR (n >= LEN(executable)) THEN RETURN END;
	executable[n] := 0X; at := SIGNED32(n)-1;
	WHILE (at >= 0) & (executable[at] # '/') DO DEC(at) END;
	IF at < 0 THEN RETURN END;
	executable[at] := 0X; Set("/bin/amd64",Names.Directory)
END Init;

PROCEDURE Open*(path: ADDRESS; flags: SIGNED64): SIGNED64;
VAR fd: SIGNED64;
BEGIN REPEAT fd := Sys.Call6(257,-100,path,flags,0,0,0) UNTIL fd # -4; RETURN fd END Open;

(* A present local object takes precedence, even if it is invalid. Do not
   retry with a different library after an ABI or symbol check fails. *)
PROCEDURE Shadow*(local: ADDRESS): BOOLEAN;
VAR stat: ARRAY 144 OF CHAR; res: SIGNED64;
BEGIN
	REPEAT res := Sys.Call6(262,-100,local,ADDRESS OF stat[0],100H,0,0) UNTIL res # -4; (* AT_SYMLINK_NOFOLLOW *)
	RETURN res # -2
END Shadow;

PROCEDURE Find*(local: ADDRESS; flags: SIGNED64): SIGNED64;
VAR full: Path; fd: SIGNED64; at,i: SIGNED32; ch: CHAR;
	PROCEDURE Length(CONST directory: ARRAY OF CHAR): SIGNED32;
	BEGIN RETURN SIGNED32(LEN(directory)-1) END Length;
BEGIN
	fd := Open(local,flags); IF (fd # -2) OR (installed[0] = 0X) OR Shadow(local) THEN RETURN fd END;
	(* Callers pass obj/amd64/Name.Obj; skip the shared relative directory. *)
	IF ~Args.MatchesPrefix(local,Names.Directory) THEN RETURN fd END;
	i := Length(Names.Directory); at := 0;
	WHILE installed[at] # 0X DO full[at] := installed[at]; INC(at) END;
	LOOP
		IF at = LEN(full) THEN RETURN -36 END;
		SYSTEM.GET(local+i,ch); full[at] := ch;
		IF ch = 0X THEN RETURN Open(ADDRESS OF full[0],flags) END;
		INC(i); INC(at)
	END
END Find;

END KernelObjectPaths.
