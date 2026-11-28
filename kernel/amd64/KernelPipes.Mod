MODULE KernelPipes;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM;

CONST Capacity* = 4096; Invalid = -22; Closed = -9; BrokenPipe* = -32;

(* Single reader, single writer. Each call transfers at most one contiguous
   span, so the other end can run before the caller retries a short transfer.
   A nonempty read returns zero only after all bytes preceding CloseWrite. *)
TYPE Pipe* = OBJECT
	VAR data: ARRAY Capacity OF CHAR; head, used: SIGNED32;
		readClosed, writeClosed: BOOLEAN;

	PROCEDURE Read*(VAR dst: ARRAY OF CHAR; offset, count: SIGNED64): SIGNED64;
	VAR n: SIGNED32;
	BEGIN {EXCLUSIVE}
		IF (offset < 0) OR (offset > LEN(dst)) OR (count < 0) OR (count > LEN(dst)-offset) THEN RETURN Invalid END;
		IF readClosed THEN RETURN Closed END;
		IF count = 0 THEN RETURN 0 END;
		AWAIT((used > 0) OR writeClosed OR readClosed);
		IF readClosed THEN RETURN Closed END;
		IF used = 0 THEN RETURN 0 END;
		n := used;
		IF n > Capacity-head THEN n := Capacity-head END;
		IF n > count THEN n := SIGNED32(count) END;
		SYSTEM.MOVE(ADDRESS OF data[head], ADDRESS OF dst[offset], n);
		head := (head+n) MOD Capacity; DEC(used, n);
		RETURN n
	END Read;

	PROCEDURE Write*(CONST src: ARRAY OF CHAR; offset, count: SIGNED64): SIGNED64;
	VAR tail, n: SIGNED32;
	BEGIN {EXCLUSIVE}
		IF (offset < 0) OR (offset > LEN(src)) OR (count < 0) OR (count > LEN(src)-offset) THEN RETURN Invalid END;
		IF writeClosed THEN RETURN Closed END;
		IF count = 0 THEN RETURN 0 END;
		AWAIT((used < Capacity) OR readClosed OR writeClosed);
		IF writeClosed THEN RETURN Closed END;
		IF readClosed THEN RETURN BrokenPipe END;
		tail := (head+used) MOD Capacity; n := Capacity-used;
		IF n > Capacity-tail THEN n := Capacity-tail END;
		IF n > count THEN n := SIGNED32(count) END;
		SYSTEM.MOVE(ADDRESS OF src[offset], ADDRESS OF data[tail], n);
		INC(used, n); RETURN n
	END Write;

	PROCEDURE CloseRead*;
	BEGIN {EXCLUSIVE} readClosed := TRUE; used := 0 END CloseRead;

	PROCEDURE CloseWrite*;
	BEGIN {EXCLUSIVE} writeClosed := TRUE END CloseWrite;
	END Pipe;

END KernelPipes.
