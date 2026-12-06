MODULE KernelFileStreams;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT F := LinuxAMD64Files, Streams;

(* Adapt A2's Files.Reader/Writer seek and buffering contract to Linux
   positioned I/O. Descriptors are borrowed, regular and not O_APPEND.
   Keep each stream under one owner's control, as in A2's Streams. *)
TYPE Reader* = OBJECT (Streams.Reader)
	VAR fd: SIGNED32; next: SIGNED64;

	PROCEDURE & Init*(fd: SIGNED32; position: SIGNED64);
	BEGIN
		SELF.fd := fd; InitReader(SELF.Receive,Streams.DefaultReaderSize); SetPos(position)
	END Init;

	PROCEDURE CanSetPos*(): BOOLEAN;
	BEGIN RETURN TRUE END CanSetPos;

	PROCEDURE SetPos*(position: Streams.Position);
	BEGIN
		IF position < 0 THEN res := -22; RETURN END;
		Reset; next := position; received := position
	END SetPos;

	(* SIZE and INTEGER here are required by the native Streams.Receiver ABI. *)
	PROCEDURE Receive(VAR buf: ARRAY OF CHAR; ofs,size,min: SIZE; VAR len: SIZE; VAR res: INTEGER);
	VAR n: SIGNED64;
	BEGIN
		len := 0; res := Streams.Ok;
		IF size = 0 THEN RETURN END;
		REPEAT
			n := F.ReadAt(fd,buf,ofs+len,size-len,next);
			IF n < 0 THEN res := INTEGER(n); RETURN END;
			IF n = 0 THEN
				IF len < min THEN res := Streams.EOF END;
				RETURN
			END;
			INC(len,n); INC(next,n)
		UNTIL len >= min
	END Receive;
END Reader;

TYPE Writer* = OBJECT (Streams.Writer)
	VAR fd: SIGNED32; next: SIGNED64;

	PROCEDURE & Init*(fd: SIGNED32; position: SIGNED64);
	BEGIN
		SELF.fd := fd; InitWriter(SELF.Send,Streams.DefaultWriterSize); SetPos(position)
	END Init;

	PROCEDURE CanSetPos*(): BOOLEAN;
	BEGIN RETURN TRUE END CanSetPos;

	PROCEDURE SetPos*(position: Streams.Position);
	BEGIN
		IF res # Streams.Ok THEN RETURN END;
		IF position < 0 THEN res := -22; RETURN END;
		Update;
		IF res = Streams.Ok THEN Reset; next := position; sent := position END
	END SetPos;

	(* Update flushes to the descriptor, not to persistent storage. SIZE and
	   INTEGER are the native Streams.Sender ABI. *)
	PROCEDURE Send(CONST buf: ARRAY OF CHAR; ofs,len: SIZE; propagate: BOOLEAN; VAR res: INTEGER);
	VAR n,done: SIGNED64;
	BEGIN
		res := Streams.Ok; done := 0;
		WHILE done < len DO
			n := F.WriteAt(fd,buf,ofs+done,len-done,next);
			IF n < 0 THEN res := INTEGER(n); RETURN ELSIF n = 0 THEN res := -5; RETURN END;
			INC(done,n); INC(next,n)
		END
	END Send;
END Writer;

END KernelFileStreams.
