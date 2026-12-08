MODULE KernelGrepFiles;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Dir := LinuxAMD64Directories, F := LinuxAMD64Files,
	FS := KernelFileStreams, Streams, Strings, Sys := LinuxAMD64Syscalls;

TYPE Match* = PROCEDURE(CONST pattern,name: ARRAY OF CHAR; patternAt,nameAt: SIGNED64): BOOLEAN;
	Visit* = PROCEDURE {DELEGATE}(reader: Streams.Reader; CONST label: ARRAY OF CHAR);
	Report* = PROCEDURE {DELEGATE}(CONST message,label: ARRAY OF CHAR);
	Path = ARRAY 4096 OF CHAR;

PROCEDURE Join(CONST prefix,leaf: ARRAY OF CHAR; VAR path: Path): BOOLEAN;
VAR n,k,i: SIGNED64; slash: BOOLEAN;
BEGIN
	n := Strings.Length(prefix); k := Strings.Length(leaf);
	slash := (n > 0) & (prefix[n-1] # '/');
	IF (n+k >= LEN(path)) OR (slash & (n+k = LEN(path)-1)) THEN RETURN FALSE END;
	COPY(prefix,path);
	IF slash THEN path[n] := '/'; INC(n) END;
	FOR i := 0 TO k DO path[n+i] := leaf[i] END;
	RETURN TRUE
END Join;

(* Borrow a checked regular descriptor for the callback. Keep file input
   streaming without copying files into the compiler's snapshot storage. *)
PROCEDURE File(CONST path,label: ARRAY OF CHAR; visit: Visit; error: Report);
VAR fd,result: SIGNED64; stat: F.Status; reader: FS.Reader;
BEGIN
	fd := F.Open(path,F.ReadOnly+F.NonBlocking+F.CloseOnExec,0);
	IF fd < 0 THEN error('cannot open',label); RETURN END;
	IF F.Stat(SIGNED32(fd),stat) # 0 THEN error('cannot open',label)
	ELSIF F.IsRegular(stat) THEN
		NEW(reader,SIGNED32(fd),0);
		IF reader = NIL THEN error('cannot allocate reader',label) ELSE visit(reader,label) END
	ELSIF stat.mode DIV 1000H MOD 16 = 4 THEN error('is a directory',label)
	ELSE error('cannot open',label)
	END;
	result := F.Close(SIGNED32(fd));
	IF result # 0 THEN error('cannot close',label) END
END File;

PROCEDURE Scan*(CONST mask: ARRAY OF CHAR; matches: Match; visit: Visit; error: Report);
VAR path,dir,pattern: Path; entry: Dir.Filename; kind: CHAR; cursor: Dir.Cursor;
	i,n,slash: SIGNED64; next: SIGNED32; wildcard,found,closed: BOOLEAN;
BEGIN
	IF (mask = '') OR (Strings.Length(mask) >= LEN(path)) THEN error('invalid filename',mask); RETURN END;
	wildcard := FALSE; i := 0;
	WHILE mask[i] # 0X DO wildcard := wildcard OR (mask[i] = '*') OR (mask[i] = '?'); INC(i) END;
	IF ~wildcard THEN File(mask,mask,visit,error); RETURN END;
	(* Match the hosted convention: explicit operands keep their spelling,
	   while glob matches are labelled by absolute paths. Ignore stale PWD. *)
	IF mask[0] = '/' THEN COPY(mask,path)
	ELSE
		IF Sys.Call3(79,ADDRESS OF dir[0],LEN(dir),0) < 0 THEN error('cannot resolve directory',''); RETURN END;
		IF ~Join(dir,mask,path) THEN error('filename too long',''); RETURN END
	END;
	n := Strings.Length(path); slash := n-1;
	WHILE path[slash] # '/' DO DEC(slash) END;
	FOR i := 0 TO n-slash-1 DO pattern[i] := path[slash+1+i] END;
	FOR i := 0 TO slash DO dir[i] := path[i] END;
	dir[slash+1] := 0X;
	IF ~Dir.Open(cursor,dir) THEN error('no files matched',mask); RETURN END;
	found := FALSE;
	LOOP
		next := Dir.Entry(cursor,entry,kind);
		IF next <= 0 THEN EXIT END;
		IF (entry # '.') & (entry # '..') & matches(pattern,entry,0,0) & ~Dir.IsDirectory(cursor,entry,kind) THEN
			found := TRUE;
			IF Join(dir,entry,path) THEN File(path,path,visit,error) ELSE error('filename too long',entry) END
		END
	END;
	closed := Dir.Close(cursor);
	IF (next < 0) OR ~closed THEN error('cannot enumerate',mask)
	ELSIF ~found THEN error('no files matched',mask)
	END
END Scan;

END KernelGrepFiles.
