MODULE KernelPipes;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

CONST DefaultCapacity* = 4096; Capacity* = DefaultCapacity; (* original default name *)
	Invalid = -22; Closed = -9; BrokenPipe* = -32;

(* Single reader, single writer. Each call transfers at most one contiguous
   span, so the other end can run before the caller retries a short transfer.
   A nonempty read returns zero only after all bytes preceding CloseWrite. *)
TYPE Pipe* = OBJECT
	VAR base: ADDRESS; limit, head, used: SIGNED64;
		readClosed, writeClosed: BOOLEAN;

	PROCEDURE &Init*;
	BEGIN limit := DefaultCapacity END Init;

	(* Caller holds the monitor. The ring is allocated on the first nonempty
	   write, so an unused or already closed pipe needs no buffer mapping. *)
	PROCEDURE DropBuffer;
	BEGIN
		IF base # 0 THEN
			IF Sys.Call3(11, base, limit, 0) # 0 THEN HALT(103) END;
			base := 0
		END
	END DropBuffer;

	PROCEDURE Read*(VAR dst: ARRAY OF CHAR; offset, count: SIGNED64): SIGNED64;
	VAR n: SIGNED64;
	BEGIN {EXCLUSIVE}
		IF (offset < 0) OR (offset > LEN(dst)) OR (count < 0) OR (count > LEN(dst)-offset) THEN RETURN Invalid END;
		IF readClosed THEN RETURN Closed END;
		IF count = 0 THEN RETURN 0 END;
		AWAIT((used > 0) OR writeClosed OR readClosed);
		IF readClosed THEN RETURN Closed END;
		IF used = 0 THEN RETURN 0 END;
		n := used;
		IF n > limit-head THEN n := limit-head END;
		IF n > count THEN n := count END;
		SYSTEM.MOVE(base+head, ADDRESS OF dst[offset], n);
		head := (head+n) MOD limit; DEC(used, n);
		IF writeClosed & (used = 0) THEN DropBuffer END;
		RETURN n
	END Read;

	PROCEDURE Write*(CONST src: ARRAY OF CHAR; offset, count: SIGNED64): SIGNED64;
	VAR tail, n: SIGNED64;
	BEGIN {EXCLUSIVE}
		IF (offset < 0) OR (offset > LEN(src)) OR (count < 0) OR (count > LEN(src)-offset) THEN RETURN Invalid END;
		IF writeClosed THEN RETURN Closed END;
		IF count = 0 THEN RETURN 0 END;
		AWAIT((used < limit) OR readClosed OR writeClosed);
		IF writeClosed THEN RETURN Closed END;
		IF readClosed THEN RETURN BrokenPipe END;
		IF base = 0 THEN
			n := Sys.Call6(9, 0, limit, 3, 22H, -1, 0); (* mmap, private anonymous RW *)
			IF n < 0 THEN RETURN n END;
			base := n
		END;
		tail := (head+used) MOD limit; n := limit-used;
		IF n > limit-tail THEN n := limit-tail END;
		IF n > count THEN n := count END;
		SYSTEM.MOVE(ADDRESS OF src[offset], base+tail, n);
		INC(used, n); RETURN n
	END Write;

	PROCEDURE CloseRead*;
	BEGIN {EXCLUSIVE} readClosed := TRUE; used := 0; DropBuffer END CloseRead;

	PROCEDURE CloseWrite*;
	BEGIN {EXCLUSIVE} writeClosed := TRUE; IF used = 0 THEN DropBuffer END END CloseWrite;
	END Pipe;

(* Select a positive byte capacity before publishing the pipe. NIL denotes
   an invalid size or failure to allocate the object. *)
PROCEDURE NewSized*(bytes: SIGNED32): Pipe;
VAR pipe: Pipe;
BEGIN
	IF bytes <= 0 THEN RETURN NIL END;
	NEW(pipe); IF pipe # NIL THEN pipe.limit := bytes END;
	RETURN pipe
END NewSized;

END KernelPipes.
