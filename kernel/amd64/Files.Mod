MODULE Files;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Compiler bootstrap subset of A2's Files.Mod (Pieter Muller,
   ETH Zurich, 2001), using its seekable reader and writer contract. *)

IMPORT SYSTEM, F := LinuxAMD64Files, Output := KernelFileOutput, Streams,
	Paths := KernelObjectPaths, Names := KernelCommandNames;

CONST PrefixLength* = 16; NameLength* = 256;
	PathDelimiter* = '/';
TYPE Position* = Streams.Position;
	FileName* = ARRAY PrefixLength+NameLength OF CHAR;
	DataBuffer = POINTER TO ARRAY OF CHAR;
	File* = OBJECT
	VAR name: FileName; data: DataBuffer; length: SIGNED64; writable: BOOLEAN; writer: Writer;

		PROCEDURE GetName*(VAR dest: ARRAY OF CHAR);
		BEGIN COPY(name,dest) END GetName;

		PROCEDURE Length*(): Position;
		BEGIN RETURN length END Length;
	END File;

	Reader* = OBJECT (Streams.Reader)
	VAR file: File; next: Position;

		PROCEDURE & InitFileReader*(file: File; pos: Position);
		BEGIN
			ASSERT(file # NIL); SELF.file := file;
			InitReader(SELF.Receive,Streams.DefaultReaderSize); SetPos(pos)
		END InitFileReader;

		PROCEDURE Base*(): File;
		BEGIN RETURN file END Base;

		PROCEDURE CanSetPos*(): BOOLEAN;
		BEGIN RETURN TRUE END CanSetPos;

		PROCEDURE SetPos*(pos: Position);
		BEGIN
			Reset; next := MIN(MAX(pos,0),file.length); received := next
		END SetPos;

		(* Native Streams.Receiver ABI uses SIZE and INTEGER. *)
		PROCEDURE Receive(VAR buf: ARRAY OF CHAR; ofs,size,min: SIZE; VAR len: SIZE; VAR res: INTEGER);
		BEGIN
			len := MIN(size,file.length-next);
			IF len > 0 THEN
				SYSTEM.MOVE(ADDRESS OF file.data[next],ADDRESS OF buf[ofs],len);
				INC(next,len)
			END;
			IF len < min THEN res := Streams.EOF ELSE res := Streams.Ok END
		END Receive;
	END Reader;

	(* A new file has one writer. No descriptors are held while building it. *)
	Writer* = OBJECT (Streams.Writer)
	VAR file: File; next: Position;

		PROCEDURE & InitFileWriter*(file: File; pos: Position);
		BEGIN
			ASSERT(file # NIL); SELF.file := file;
			InitWriter(SELF.Send,Streams.DefaultWriterSize);
			IF ~file.writable THEN res := -9
			ELSIF file.writer # NIL THEN res := -16
			ELSE
				file.writer := SELF; next := MIN(MAX(pos,0),file.length); sent := next
			END
		END InitFileWriter;

		PROCEDURE Base*(): File;
		BEGIN RETURN file END Base;

		PROCEDURE CanSetPos*(): BOOLEAN;
		BEGIN RETURN TRUE END CanSetPos;

		PROCEDURE SetPos*(pos: Position);
		BEGIN
			Update;
			IF res = Streams.Ok THEN Reset; next := MIN(MAX(pos,0),file.length); sent := next END
		END SetPos;

		PROCEDURE Send(CONST buf: ARRAY OF CHAR; ofs,len: SIZE; propagate: BOOLEAN; VAR res: INTEGER);
		VAR needed,capacity: SIGNED64; data: DataBuffer;
		BEGIN
			IF ~file.writable OR (file.writer # SELF) THEN res := -9; RETURN END;
			res := Streams.Ok;
			IF len = 0 THEN RETURN END;
			IF len > MAX(SIGNED64)-next THEN res := -75; RETURN END;
			needed := next+len; capacity := 0;
			IF file.data # NIL THEN capacity := LEN(file.data^) END;
			IF needed > capacity THEN
				IF capacity <= MAX(SIGNED64) DIV 2 THEN capacity := 2*capacity END;
				NEW(data,MAX(Streams.DefaultWriterSize,MAX(needed,capacity)));
				IF data = NIL THEN res := -12; RETURN END;
				IF file.length > 0 THEN SYSTEM.MOVE(ADDRESS OF file.data[0],ADDRESS OF data[0],file.length) END;
				file.data := data
			END;
			SYSTEM.MOVE(ADDRESS OF buf[ofs],ADDRESS OF file.data[next],len);
			next := needed; file.length := MAX(file.length,next)
		END Send;
	END Writer;

PROCEDURE TextLength(CONST name: ARRAY OF CHAR): SIGNED64;
VAR n: SIGNED64;
BEGIN
	n := 0; WHILE (n < LEN(name)) & (name[n] # 0X) DO INC(n) END;
	RETURN n
END TextLength;

PROCEDURE ValidName(CONST name: ARRAY OF CHAR): BOOLEAN;
VAR n: SIGNED64;
BEGIN
	n := TextLength(name);
	RETURN (n > 0) & (n < LEN(name)) & (n < PrefixLength+NameLength)
END ValidName;

(* Fox keeps readers without closing them. Snapshot regular inputs into
   traced memory and close the descriptor before returning. A short read
   due to truncation ends the snapshot; subsequent growth is not read. *)
PROCEDURE Snapshot(CONST name: ARRAY OF CHAR; fd: SIGNED64): File;
VAR file: File; status: F.Status; n,result: SIGNED64;
BEGIN
	IF fd < 0 THEN RETURN NIL END;
	file := NIL;
	IF (F.Stat(SIGNED32(fd),status) = 0) & F.IsRegular(status) & (status.bytes >= 0) THEN
		NEW(file);
		IF file # NIL THEN
			COPY(name,file.name);
			NEW(file.data,status.bytes);
			IF file.data = NIL THEN file := NIL
			ELSE
				LOOP
					IF file.length = status.bytes THEN EXIT END;
					n := F.ReadAt(SIGNED32(fd),file.data^,file.length,status.bytes-file.length,file.length);
					IF n < 0 THEN file := NIL; EXIT ELSIF n = 0 THEN EXIT END;
					INC(file.length,n)
				END
			END
		END
	END;
	result := F.Close(SIGNED32(fd));
	IF result # 0 THEN RETURN NIL END;
	RETURN file
END Snapshot;

CONST ReadFlags = F.ReadOnly+F.CloseOnExec+F.NonBlocking;

PROCEDURE Old*(CONST name: ARRAY OF CHAR): File;
BEGIN
	IF ~ValidName(name) THEN RETURN NIL END;
	RETURN Snapshot(name,F.Open(name,ReadFlags,0))
END Old;

(* Unlike Old, this is a search for a module interface, not a path supplied
   by the user. An error on a present candidate ends the search. *)
PROCEDURE OldSymbol*(CONST directory,module,extension: ARRAY OF CHAR; VAR chosen: FileName): File;
VAR leaf,project: FileName; fd,m,e,d,p,i: SIGNED64;
	PROCEDURE Open(CONST name: FileName): SIGNED64;
	VAR result: SIGNED64;
	BEGIN
		result := F.Open(name,ReadFlags,0);
		IF (result = -2) & Paths.Shadow(ADDRESS OF name[0]) THEN RETURN -40 END;
		RETURN result
	END Open;
BEGIN
	chosen := '';
	m := TextLength(module); e := TextLength(extension); d := TextLength(directory); p := TextLength(Names.Directory);
	IF (m = 0) OR (m = LEN(module)) OR (e = LEN(extension)) OR (d = LEN(directory)) OR
		(d+m+e >= LEN(chosen)) OR (p+m+e >= LEN(project)) THEN RETURN NIL END;
	COPY(module,leaf); FOR i := 0 TO e DO leaf[m+i] := extension[i] END;
	COPY(directory,chosen); FOR i := 0 TO m+e DO chosen[d+i] := leaf[i] END;
	fd := Open(chosen); IF fd # -2 THEN RETURN Snapshot(chosen,fd) END;
	IF d # 0 THEN
		fd := Open(leaf); IF fd # -2 THEN chosen := leaf; RETURN Snapshot(chosen,fd) END
	END;
	COPY(Names.Directory,project); FOR i := 0 TO m+e DO project[p+i] := leaf[i] END;
	IF chosen # project THEN
		fd := Open(project); IF fd # -2 THEN chosen := project; RETURN Snapshot(chosen,fd) END
	END;
	chosen := project;
	RETURN Snapshot(chosen,Paths.OpenInstalled(ADDRESS OF leaf[0],ReadFlags))
END OldSymbol;

PROCEDURE OpenReader*(VAR b: Reader; file: File; pos: Position);
BEGIN IF file = NIL THEN b := NIL ELSE NEW(b,file,pos) END END OpenReader;

PROCEDURE Length*(file: File): Position;
BEGIN IF file = NIL THEN RETURN 0 END; RETURN file.Length() END Length;

PROCEDURE New*(CONST name: ARRAY OF CHAR): File;
VAR file: File;
BEGIN
	IF ~ValidName(name) THEN RETURN NIL END;
	NEW(file);
	IF file # NIL THEN COPY(name,file.name); file.writable := TRUE END;
	RETURN file
END New;

PROCEDURE OpenWriter*(VAR b: Writer; file: File; pos: Position);
BEGIN IF file = NIL THEN b := NIL ELSE NEW(b,file,pos) END END OpenWriter;

(* Return an error to callers that can report it. A failure before rename
   never replaces an existing output. After success the file is a snapshot. *)
PROCEDURE RegisterResult*(file: File): SIGNED64;
VAR out: Output.Output; done,n,status,ignored: SIGNED64;
BEGIN
	IF (file = NIL) OR ~file.writable THEN RETURN -22 END;
	IF file.writer # NIL THEN
		file.writer.Update;
		IF file.writer.res # Streams.Ok THEN RETURN file.writer.res END
	END;
	status := Output.Begin(out,file.name,1B6H); (* 0666, filtered by umask *)
	IF status # 0 THEN RETURN status END;
	done := 0;
	LOOP
		IF done = file.length THEN EXIT END;
		n := F.WriteAt(Output.Descriptor(out),file.data^,done,file.length-done,done);
		IF n <= 0 THEN
			ignored := Output.Abort(out);
			IF n < 0 THEN RETURN n ELSE RETURN -5 END
		END;
		INC(done,n)
	END;
	status := Output.Commit(out);
	IF status = 0 THEN file.writable := FALSE; file.writer := NIL END;
	RETURN status
END RegisterResult;

(* Native A2's compatibility signature has no result. Do not silently
   report a successful compiler export after a failed publish. *)
PROCEDURE Register*(file: File);
BEGIN IF (file # NIL) & (RegisterResult(file) # 0) THEN HALT(2907) END END Register;

(* Native A2 path helpers, restricted to Linux pathnames. Stage their results
   so callers can reuse the input array as the output, as Fox does. *)
PROCEDURE Append(VAR dest: FileName; VAR at: SIGNED64; CONST src: ARRAY OF CHAR);
VAR i: SIGNED64;
BEGIN
	i := 0;
	WHILE (at < LEN(dest)-1) & (i < LEN(src)) & (src[i] # 0X) DO dest[at] := src[i]; INC(at); INC(i) END;
	dest[at] := 0X
END Append;

PROCEDURE JoinPath*(CONST path,name: ARRAY OF CHAR; VAR pathname: ARRAY OF CHAR);
VAR dest: FileName; at: SIGNED64;
BEGIN
	at := 0; Append(dest,at,path);
	IF (at > 0) & (dest[at-1] # PathDelimiter) THEN Append(dest,at,'/') END;
	Append(dest,at,name); COPY(dest,pathname)
END JoinPath;

PROCEDURE JoinExtension*(CONST name,extension: ARRAY OF CHAR; VAR filename: ARRAY OF CHAR);
VAR dest: FileName; at: SIGNED64;
BEGIN
	at := 0; Append(dest,at,name);
	IF (LEN(extension) > 0) & (extension[0] # 0X) & (extension[0] # '.') THEN Append(dest,at,'.') END;
	Append(dest,at,extension); COPY(dest,filename)
END JoinExtension;

PROCEDURE SplitPath*(CONST pathname: ARRAY OF CHAR; VAR path,name: ARRAY OF CHAR);
VAR dir,leaf: FileName; n,slash,i,j: SIGNED64;
BEGIN
	n := MIN(TextLength(pathname),LEN(dir)-1); slash := -1;
	FOR i := 0 TO n-1 DO IF pathname[i] = PathDelimiter THEN slash := i END END;
	FOR i := 0 TO slash-1 DO dir[i] := pathname[i] END;
	IF slash = 0 THEN dir := '/' ELSE dir[MAX(0,slash)] := 0X END;
	j := 0;
	FOR i := slash+1 TO n-1 DO leaf[j] := pathname[i]; INC(j) END;
	leaf[j] := 0X; COPY(dir,path); COPY(leaf,name)
END SplitPath;

(* INTEGER is the native Files.CreateDirectory result ABI. The compiler
   creates parents and children separately. *)
PROCEDURE CreateDirectory*(CONST path: ARRAY OF CHAR; VAR res: INTEGER);
BEGIN res := INTEGER(F.MakeDirectory(path,1FFH)) END CreateDirectory;

END Files.
