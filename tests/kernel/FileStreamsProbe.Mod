MODULE FileStreamsProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT F := LinuxAMD64Files, FS := KernelFileStreams, Streams, Sys := LinuxAMD64Syscalls;

CONST Far = 100000000H + 31; Marker = -123456789012345;

PROCEDURE Check(): SIGNED32;
VAR fd, n: SIGNED32; result,value: SIGNED64; stat: F.Status;
	w: FS.Writer; r,other: FS.Reader; byte: ARRAY 1 OF CHAR;
BEGIN
	byte[0] := 'x'; IF F.Open(byte,F.ReadOnly,0) # -22 THEN RETURN 1 END;
	result := F.Open('file streams data',F.ReadWrite+F.Create+F.Exclusive+F.CloseOnExec,180H);
	IF result < 0 THEN RETURN 2 END;
	fd := SIGNED32(result);
	IF F.Open('file streams data',F.ReadWrite+F.Create+F.Exclusive,180H) # -17 THEN RETURN 3 END;
	NEW(w,fd,0); IF w = NIL THEN RETURN 4 END;
	FOR n := 0 TO 8192 DO w.Char(CHR(n MOD 251)) END;
	IF w.Pos() # 8193 THEN RETURN 5 END;
	w.SetPos(Far); w.RawInt64(Marker); w.Update;
	IF (w.res # Streams.Ok) OR (w.Pos() # Far+8) THEN RETURN 6 END;
	IF (F.Stat(fd,stat) # 0) OR ~F.IsRegular(stat) OR (stat.bytes # Far+8) OR
		(stat.inode = 0) OR (stat.modifiedNanos < 0) OR (stat.modifiedNanos >= 1000000000) THEN RETURN 7 END;
	NEW(r,fd,0); NEW(other,fd,Far);
	IF (r = NIL) OR (other = NIL) OR ~r.CanSetPos() OR ~w.CanSetPos() THEN RETURN 8 END;
	FOR n := 0 TO 8192 DO IF r.Get() # CHR(n MOD 251) THEN RETURN 9 END END;
	other.RawInt64(value); IF (value # Marker) OR (other.Pos() # Far+8) THEN RETURN 10 END;
	IF (other.Get() # 0X) OR (other.res # Streams.EOF) THEN RETURN 11 END;
	other.SetPos(8192); IF (other.Get() # CHR(8192 MOD 251)) OR (other.Pos() # 8193) THEN RETURN 12 END;
	IF (r.Pos() # 8193) OR (r.Get() # 0X) OR (r.res # Streams.Ok) THEN RETURN 13 END;
	IF Sys.Call3(8,fd,0,1) # 0 THEN RETURN 14 END; (* shared file offset never moved *)
	IF (F.ReadAt(fd,byte,-1,1,0) # -22) OR (F.WriteAt(fd,byte,0,1,MAX(SIGNED64)) # -22) THEN RETURN 15 END;
	IF F.Close(fd) # 0 THEN RETURN 16 END;
	result := F.Open('file streams data',F.ReadOnly+F.CloseOnExec,0);
	IF result < 0 THEN RETURN 17 END;
	fd := SIGNED32(result); NEW(w,fd,0); IF w = NIL THEN RETURN 18 END;
	w.Char('q'); w.Update; w.SetPos(Far);
	IF (w.res # -9) OR (w.Pos() # 1) THEN RETURN 19 END;
	IF F.Close(fd) # 0 THEN RETURN 20 END;
	RETURN 0
END Check;

BEGIN Sys.ExitThread(Check()) END FileStreamsProbe.
