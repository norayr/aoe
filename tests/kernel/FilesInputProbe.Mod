MODULE FilesInputProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Files, F := LinuxAMD64Files, S := Streams, Sys := LinuxAMD64Syscalls;

PROCEDURE Check(): SIGNED32;
VAR f,other: Files.File; r,t: Files.Reader; name: Files.FileName; i: SIGNED32;
BEGIN
	IF (Files.Old('missing') # NIL) OR (Files.Old('.') # NIL) OR (Files.Old('not regular') # NIL) THEN RETURN 1 END;
	f := Files.Old('source input.Mod');
	IF (f = NIL) OR (Files.Length(f) # 9001) THEN RETURN 2 END;
	f.GetName(name); IF name # 'source input.Mod' THEN RETURN 3 END;
	(* Keep the original snapshot even after replacement of the pathname. *)
	IF F.RenameAt(-100,'replacement.Mod','source input.Mod') # 0 THEN RETURN 4 END;
	FOR i := 1 TO 96 DO
		other := Files.Old('source input.Mod');
		IF (other = NIL) OR (other.Length() # 1) THEN RETURN 5 END
	END;
	Files.OpenReader(r,f,0); NEW(t,f,8191);
	IF (r = NIL) OR (t = NIL) OR (r.Base() # f) OR ~t.CanSetPos() THEN RETURN 6 END;
	IF (t.Get() # CHR(65+8191 MOD 26)) OR (t.Pos() # 8192) OR (r.Pos() # 0) THEN RETURN 7 END;
	FOR i := 0 TO 9000 DO
		IF r.Get() # CHR(65+i MOD 26) THEN RETURN 8 END
	END;
	IF (r.Get() # 0X) OR (r.res # S.EOF) THEN RETURN 9 END;
	r.SetPos(-1); IF (r.Pos() # 0) OR (r.Get() # 'A') THEN RETURN 10 END;
	r.SetPos(10000); IF (r.Pos() # 9001) OR (r.Get() # 0X) OR (r.res # S.EOF) THEN RETURN 11 END;
	Files.OpenReader(t,other,0); IF (t = NIL) OR (t.Get() # 'Z') THEN RETURN 12 END;
	other := Files.Old('empty.Mod');
	IF (other = NIL) OR (other.Length() # 0) THEN RETURN 13 END;
	Files.OpenReader(t,other,0); IF (t.Get() # 0X) OR (t.res # S.EOF) THEN RETURN 14 END;
	RETURN 0
END Check;

BEGIN Sys.ExitThread(Check()) END FilesInputProbe.
