MODULE FileOutputProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, F := LinuxAMD64Files, FS := KernelFileStreams, O := KernelFileOutput, S := Streams,
	Sys := LinuxAMD64Syscalls;

CONST Path = 'output place/test.Obj'; Old = -123; New = 9876543210;

PROCEDURE Write(fd: SIGNED32; value: SIGNED64): BOOLEAN;
VAR writer: FS.Writer;
BEGIN
	NEW(writer,fd,0); IF writer = NIL THEN RETURN FALSE END;
	writer.RawInt64(value); writer.Update; RETURN writer.res = S.Ok
END Write;

PROCEDURE Value(fd: SIGNED32; want: SIGNED64): BOOLEAN;
VAR reader: FS.Reader; got: SIGNED64;
BEGIN
	NEW(reader,fd,0); IF reader = NIL THEN RETURN FALSE END;
	reader.RawInt64(got); RETURN (reader.res = S.Ok) & (got = want)
END Value;

PROCEDURE Check(): SIGNED32;
VAR output: O.Output; result: SIGNED64; fd,oldFd,cwd: SIGNED32; status: F.Status;
	root: ARRAY 2 OF CHAR;
BEGIN
	IF O.Descriptor(output) # -1 THEN RETURN 1 END;
	IF (O.Begin(output,'output place/',180H) # -22) OR (O.Begin(output,'output place/.',180H) # -22) THEN RETURN 2 END;
	IF O.Begin(output,'missing/place/test.Obj',180H) # -2 THEN RETURN 3 END;
	IF O.Begin(output,Path,180H) # 0 THEN RETURN 4 END;
	IF F.Open(Path,F.ReadOnly,0) # -2 THEN RETURN 5 END;
	IF ~Write(O.Descriptor(output),Old) OR (O.Commit(output) # 0) THEN RETURN 6 END;
	result := F.Open(Path,F.ReadOnly+F.CloseOnExec,0);
	IF result < 0 THEN RETURN 7 END;
	oldFd := SIGNED32(result);
	IF O.Begin(output,Path,180H) # 0 THEN RETURN 8 END;
	fd := O.Descriptor(output);
	IF (O.Begin(output,Path,180H) # -16) OR ~Write(fd,New) OR ~Value(oldFd,Old) THEN RETURN 9 END;
	IF (O.Abort(output) # 0) OR (O.Descriptor(output) # -1) OR (F.Stat(fd,status) # -9) THEN RETURN 10 END;
	result := F.Open(Path,F.ReadOnly,0);
	IF result < 0 THEN RETURN 11 END;
	fd := SIGNED32(result); IF ~Value(fd,Old) OR (F.Close(fd) # 0) THEN RETURN 12 END;
	IF O.Begin(output,Path,1C0H) # 0 THEN RETURN 13 END; (* 0700 *)
	IF ~Write(O.Descriptor(output),New) THEN RETURN 14 END;
	result := F.Open('.',F.Directory+F.CloseOnExec,0);
	IF result < 0 THEN RETURN 15 END;
	cwd := SIGNED32(result); root := '/';
	IF Sys.Call3(80,ADDRESS OF root[0],0,0) # 0 THEN RETURN 16 END; (* chdir *)
	result := O.Commit(output);
	IF (Sys.Call3(81,cwd,0,0) # 0) OR (F.Close(cwd) # 0) OR (result # 0) THEN RETURN 17 END; (* fchdir *)
	IF ~Value(oldFd,Old) OR (F.Close(oldFd) # 0) THEN RETURN 18 END;
	result := F.Open(Path,F.ReadOnly,0);
	IF result < 0 THEN RETURN 19 END;
	fd := SIGNED32(result); IF ~Value(fd,New) OR (F.Close(fd) # 0) THEN RETURN 20 END;
	IF O.Begin(output,'output place/blocked',180H) # 0 THEN RETURN 21 END;
	IF (O.Commit(output) >= 0) OR (O.Descriptor(output) # -1) THEN RETURN 22 END;
	IF O.Abort(output) # -22 THEN RETURN 23 END;
	RETURN 0
END Check;

BEGIN Sys.ExitThread(Check()) END FileOutputProbe.
