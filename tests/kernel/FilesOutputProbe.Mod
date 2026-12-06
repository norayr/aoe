MODULE FilesOutputProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Files, S := Streams, Sys := LinuxAMD64Syscalls;

CONST Path = 'obj/amd64/result.Obj'; Marker = -123456789012345;

PROCEDURE Check(): SIGNED32;
VAR file,old,saved: Files.File; w,other: Files.Writer; r: Files.Reader;
	name,dir,leaf: Files.FileName; i: SIGNED32; res: INTEGER; value: SIGNED64;
BEGIN
	Files.CreateDirectory('obj',res); IF res # 0 THEN RETURN 1 END;
	Files.CreateDirectory('obj/amd64',res); IF res # 0 THEN RETURN 2 END;
	Files.CreateDirectory('obj/amd64',res); IF res # -17 THEN RETURN 3 END;
	name := 'result'; Files.JoinPath('obj/amd64/',name,name); Files.JoinExtension(name,'.Obj',name);
	IF name # Path THEN RETURN 4 END;
	Files.SplitPath(name,dir,name);
	IF (dir # 'obj/amd64') OR (name # 'result.Obj') THEN RETURN 5 END;
	name := '/test'; Files.SplitPath(name,name,leaf);
	IF (name # '/') OR (leaf # 'test') THEN RETURN 6 END;
	old := Files.New(Path); IF old = NIL THEN RETURN 7 END;
	Files.OpenWriter(w,old,0); IF w = NIL THEN RETURN 8 END;
	w.Char('x'); Files.Register(old);
	(* Abandoned outputs never open a file; keep the old destination intact. *)
	FOR i := 1 TO 96 DO
		file := Files.New(Path); IF file = NIL THEN RETURN 9 END;
		NEW(w,file,0); IF w = NIL THEN RETURN 10 END;
		w.Char('a'); w.Update; IF w.res # S.Ok THEN RETURN 11 END
	END;
	saved := Files.Old(Path); IF (saved = NIL) OR (saved.Length() # 1) THEN RETURN 12 END;
	Files.OpenReader(r,saved,0); IF (r = NIL) OR (r.Get() # 'x') THEN RETURN 13 END;
	file := Files.New(Path); IF file = NIL THEN RETURN 14 END;
	NEW(w,file,0); NEW(other,file,0);
	IF (w = NIL) OR (other = NIL) OR (other.res # -16) OR (w.Base() # file) OR ~w.CanSetPos() THEN RETURN 15 END;
	FOR i := 0 TO 9000 DO w.Char(CHR(65+i MOD 26)) END;
	w.SetPos(4094); w.RawInt64(Marker);
	IF (w.Pos() # 4102) OR (Files.RegisterResult(file) # 0) THEN RETURN 16 END;
	IF Files.RegisterResult(file) # -22 THEN RETURN 17 END;
	w.Char('q'); w.Update; IF w.res # -9 THEN RETURN 18 END;
	file := Files.Old(Path); IF (file = NIL) OR (file.Length() # 9001) THEN RETURN 19 END;
	Files.OpenReader(r,file,4093);
	IF (r = NIL) OR (r.Get() # CHR(65+4093 MOD 26)) THEN RETURN 20 END;
	r.RawInt64(value);
	IF (value # Marker) OR (r.Get() # CHR(65+4102 MOD 26)) THEN RETURN 21 END;
	NEW(w,file,0); IF (w = NIL) OR (w.res # -9) THEN RETURN 22 END;
	file := Files.New('obj/amd64');
	IF (file = NIL) OR (Files.RegisterResult(file) >= 0) THEN RETURN 23 END;
	file := Files.New('obj/amd64/empty.Sym');
	IF (file = NIL) OR (Files.RegisterResult(file) # 0) THEN RETURN 24 END;
	RETURN 0
END Check;

BEGIN Sys.ExitThread(Check()) END FilesOutputProbe.
