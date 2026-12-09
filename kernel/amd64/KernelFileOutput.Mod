MODULE KernelFileOutput;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, F := LinuxAMD64Files, Sys := LinuxAMD64Syscalls;

CONST Prefix = '.aoe-output-'; GetRandom = 318;
	Invalid = -22; Busy = -16; Exists = -17; Interrupted = -4;

TYPE Output* = RECORD
	dir,fd: SIGNED32; active: BOOLEAN;
	name: ARRAY 256 OF CHAR; temp: ARRAY 32 OF CHAR
END;

PROCEDURE Split(CONST path: ARRAY OF CHAR; VAR parent,name: ARRAY OF CHAR): BOOLEAN;
VAR n,slash,i: SIGNED64;
BEGIN
	n := 0; slash := 0;
	WHILE (n < LEN(path)) & (path[n] # 0X) DO
		IF path[n] = '/' THEN slash := n+1 END;
		INC(n)
	END;
	IF (n = LEN(path)) OR (n = slash) OR (n >= LEN(parent)) OR (n-slash >= LEN(name)) THEN RETURN FALSE END;
	IF slash = 0 THEN parent := '.'
	ELSE
		FOR i := 0 TO slash-1 DO parent[i] := path[i] END;
		parent[slash] := 0X
	END;
	FOR i := 0 TO n-slash-1 DO name[i] := path[slash+i] END;
	name[n-slash] := 0X;
	RETURN (name # '.') & (name # '..')
END Split;

PROCEDURE Digit(n: UNSIGNED8): CHAR;
BEGIN IF n < 10 THEN RETURN CHR(ORD('0')+n) END; RETURN CHR(ORD('a')+n-10) END Digit;

PROCEDURE MakeName(VAR path: ARRAY OF CHAR): SIGNED64;
VAR data: ARRAY 8 OF UNSIGNED8; n,result,i,offset: SIGNED64;
BEGIN
	n := 0;
	WHILE n < LEN(data) DO
		REPEAT result := Sys.Call3(GetRandom,ADDRESS OF data[n],LEN(data)-n,0) UNTIL result # Interrupted;
		IF result < 0 THEN RETURN result ELSIF result = 0 THEN RETURN -5 END;
		INC(n,result)
	END;
	path := Prefix; offset := 0;
	WHILE path[offset] # 0X DO INC(offset) END;
	FOR i := 0 TO LEN(data)-1 DO
		path[offset+2*i] := Digit(data[i] DIV 16); path[offset+2*i+1] := Digit(data[i] MOD 16)
	END;
	path[offset+2*LEN(data)] := 0X;
	RETURN 0
END MakeName;

(* Like A2 UnixFiles.New0/Register0, prepare a separate file before
   publishing its final name. Pin the destination directory: neither a cwd
   change nor an ancestor rename may redirect this transaction. Start with
   a zeroed descriptor, and never copy or share an active transaction. *)
PROCEDURE Begin*(VAR out: Output; CONST path: ARRAY OF CHAR; mode: UNSIGNED32): SIGNED64;
VAR parent: ARRAY 4096 OF CHAR; fd,result,ignored: SIGNED64; tries: SIGNED32;
BEGIN
	IF out.active THEN RETURN Busy END;
	IF ~Split(path,parent,out.name) THEN RETURN Invalid END;
	fd := F.Open(parent,F.Directory+F.CloseOnExec+F.PathOnly,0);
	IF fd < 0 THEN RETURN fd END;
	out.dir := SIGNED32(fd); tries := 0;
	LOOP
		result := MakeName(out.temp);
		IF result # 0 THEN EXIT END;
		IF out.temp = out.name THEN result := Exists
		ELSE result := F.OpenAt(out.dir,out.temp,F.ReadWrite+F.Create+F.Exclusive+F.CloseOnExec,mode)
		END;
		INC(tries);
		IF (result # Exists) OR (tries = 16) THEN EXIT END
	END;
	IF result < 0 THEN ignored := F.Close(out.dir); RETURN result END;
	out.fd := SIGNED32(result); out.active := TRUE;
	RETURN 0
END Begin;

(* Borrow this fd for KernelFileStreams.Writer. Flush and check writer.res
   before Commit; neither close the fd yourself nor use it after Finish. *)
PROCEDURE Descriptor*(CONST out: Output): SIGNED32;
BEGIN IF out.active THEN RETURN out.fd END; RETURN -1 END Descriptor;

(* Compare rename destinations, not file contents. A symlink or hard link
   at either leaf is replaced, not followed; aliases of a parent matter. *)
PROCEDURE SameDestination*(CONST left,right: Output): SIGNED64;
VAR a,b: F.Status; status: SIGNED64;
BEGIN
	IF ~left.active OR ~right.active THEN RETURN Invalid END;
	IF left.name # right.name THEN RETURN 0 END;
	status := F.Stat(left.dir,a); IF status # 0 THEN RETURN status END;
	status := F.Stat(right.dir,b); IF status # 0 THEN RETURN status END;
	IF (a.device = b.device) & (a.inode = b.inode) THEN RETURN 1 ELSE RETURN 0 END
END SameDestination;

(* Check before committing either member of a multi-output operation. A
   concurrent rename can still invalidate this check before Commit. *)
PROCEDURE CheckDestination*(CONST out: Output): SIGNED64;
VAR info: F.Status; status: SIGNED64; kind: UNSIGNED32;
BEGIN
	IF ~out.active THEN RETURN Invalid END;
	status := F.StatEntry(out.dir,out.name,info);
	IF status = -2 THEN RETURN 0 END;
	IF status # 0 THEN RETURN status END;
	kind := info.mode DIV 1000H MOD 16;
	IF (kind = 8) OR (kind = 10) THEN RETURN 0 ELSE RETURN Invalid END
END CheckDestination;

PROCEDURE Finish(VAR out: Output; publish: BOOLEAN): SIGNED64;
VAR result,cleanup: SIGNED64;
BEGIN
	IF ~out.active THEN RETURN Invalid END;
	result := F.Close(out.fd);
	IF publish & (result = 0) THEN result := F.RenameAt(out.dir,out.temp,out.name) END;
	IF ~publish OR (result # 0) THEN
		cleanup := F.UnlinkAt(out.dir,out.temp);
		IF result = 0 THEN result := cleanup END
	END;
	cleanup := F.Close(out.dir); out.active := FALSE;
	RETURN result
END Finish;

(* Atomic name replacement, not a crash-durability guarantee. *)
PROCEDURE Commit*(VAR out: Output): SIGNED64;
BEGIN RETURN Finish(out,TRUE) END Commit;

PROCEDURE Abort*(VAR out: Output): SIGNED64;
BEGIN RETURN Finish(out,FALSE) END Abort;

END KernelFileOutput.
