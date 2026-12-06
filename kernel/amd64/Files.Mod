MODULE Files;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Read-only compiler bootstrap subset of A2's Files.Mod (Pieter Muller,
   ETH Zurich, 2001), using the seekable reader contract of that module. *)

IMPORT SYSTEM, F := LinuxAMD64Files, Streams;

CONST PrefixLength* = 16; NameLength* = 256;
TYPE Position* = Streams.Position;
	FileName* = ARRAY PrefixLength+NameLength OF CHAR;
	Bytes = POINTER TO ARRAY OF CHAR;
	File* = OBJECT
	VAR name: FileName; data: Bytes; length: SIGNED64;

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

(* Fox keeps readers without closing them. Snapshot regular inputs into
   traced memory and close the descriptor before returning. A short read
   due to truncation ends the snapshot; subsequent growth is not read. *)
PROCEDURE Old*(CONST name: ARRAY OF CHAR): File;
VAR file: File; status: F.Status; fd,n,result: SIGNED64;
BEGIN
	n := 0; WHILE (n < LEN(name)) & (name[n] # 0X) DO INC(n) END;
	IF (n >= LEN(name)) OR (n >= PrefixLength+NameLength) THEN RETURN NIL END;
	fd := F.Open(name,F.ReadOnly+F.CloseOnExec+F.NonBlocking,0);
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
END Old;

PROCEDURE OpenReader*(VAR b: Reader; file: File; pos: Position);
BEGIN IF file = NIL THEN b := NIL ELSE NEW(b,file,pos) END END OpenReader;

PROCEDURE Length*(file: File): Position;
BEGIN IF file = NIL THEN RETURN 0 END; RETURN file.Length() END Length;

END Files.
