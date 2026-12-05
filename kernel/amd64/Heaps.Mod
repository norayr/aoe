MODULE Heaps;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, M := KernelMutexes, Sys := LinuxAMD64Syscalls;

CONST Alignment = 16;
	ChunkBytes = 1024*1024; SmallLimit = 64*1024;

VAR heapLock: M.Mutex; cursor,limit: ADDRESS;

PROCEDURE Map(bytes: SIGNED64): ADDRESS;
VAR base: SIGNED64;
BEGIN
	base := Sys.Call6(9,0,bytes,3,22H,-1,0); (* mmap RW, private anonymous *)
	IF base < 0 THEN RETURN 0 END;
	RETURN base
END Map;

(* Like A2's Machine.ExpandHeap, acquire storage in larger extents. Small
   blocks take aligned slices from fresh pages; never reuse old bytes. *)
PROCEDURE Small(bytes: SIGNED64): ADDRESS;
VAR base: ADDRESS; rounded: SIGNED64;
BEGIN
	rounded := (bytes+Alignment-1) DIV Alignment * Alignment;
	IF M.Lock(heapLock) # 0 THEN HALT(105) END;
	IF rounded > limit-cursor THEN
		base := Map(ChunkBytes);
		IF base # 0 THEN cursor := base; limit := base+ChunkBytes END
	END;
	base := 0;
	IF rounded <= limit-cursor THEN base := cursor; INC(cursor,rounded) END;
	IF M.Unlock(heapLock) # 0 THEN HALT(105) END;
	RETURN base
END Small;

(* Freestanding subset of the A2 Heaps ABI. Unlike source/Heaps.Mod this
   allocator installs no GC headers. Anonymous mappings are zero-filled,
   aligned, and live until process exit. *)
PROCEDURE NewSys*(VAR p: ANY; bytes: SIGNED64; realtime: BOOLEAN);
VAR base: ADDRESS;
BEGIN
	p := NIL;
	IF realtime OR (bytes < 0) THEN RETURN END;
	IF bytes = 0 THEN bytes := 1 END;
	IF bytes <= SmallLimit THEN base := Small(bytes) ELSE base := Map(bytes) END;
	IF base # 0 THEN p := SYSTEM.VAL(ANY,base) END
END NewSys;

(* Fox's simple descriptor starts with the payload size. A traced record
   pointer has its dynamic tag in the word immediately before the payload. *)
PROCEDURE NewRec*(VAR p: ANY; tag: ADDRESS; realtime: BOOLEAN);
CONST Prefix = 16; (* preserve 16-byte alignment of the mmap base *)
VAR size: SIGNED64; storage: ANY; data: ADDRESS;
BEGIN
	p := NIL;
	IF realtime OR (tag = 0) THEN RETURN END;
	SYSTEM.GET(tag,size);
	IF (size < 0) OR (size > MAX(SIGNED64)-Prefix) THEN RETURN END;
	IF size = 0 THEN size := 1 END;
	NewSys(storage,Prefix+size,FALSE);
	IF storage = NIL THEN RETURN END;
	data := SYSTEM.VAL(ADDRESS,storage)+Prefix;
	SYSTEM.PUT(data-SIZEOF(ADDRESS),tag);
	p := SYSTEM.VAL(ANY,data)
END NewRec;

(* Match A2's NewArray layout: two words before the dimension table and
   lengths reversed from the order Fox placed them on the call stack.
   For traced elements preserve A2's element tag, count and data address,
   but leave the heap block link zero: there is no collector yet. *)
PROCEDURE NewArray*(CONST dimensions: ARRAY OF SIGNED64; tag: ADDRESS; staticElements,elementSize: SIGNED64; VAR dest: ANY);
VAR count,header,prefix,elements,i,length: SIGNED64; base: ADDRESS; storage: ANY;
BEGIN
	dest := NIL; count := LEN(dimensions);
	IF (staticElements < 0) OR (elementSize < 0) OR (count > MAX(SIGNED64) DIV SIZEOF(ADDRESS)-4) THEN RETURN END;
	header := (count+2)*SIZEOF(ADDRESS);
	IF tag = 0 THEN prefix := 0 ELSE prefix := 2*SIZEOF(ADDRESS) END;
	elements := staticElements;
	FOR i := 0 TO count-1 DO
		length := dimensions[i]; IF length < 0 THEN RETURN END;
		IF length = 0 THEN elements := 0 END
	END;
	IF elements # 0 THEN
		FOR i := 0 TO count-1 DO
			length := dimensions[i]; IF elements > MAX(SIGNED64) DIV length THEN RETURN END;
			elements := elements*length
		END;
		IF elementSize > (MAX(SIGNED64)-header-prefix) DIV elements THEN RETURN END
	END;
	NewSys(storage,prefix+header+elements*elementSize,FALSE); IF storage = NIL THEN RETURN END;
	base := SYSTEM.VAL(ADDRESS,storage)+prefix;
	IF tag # 0 THEN
		SYSTEM.PUT(base-SIZEOF(ADDRESS),tag);
		SYSTEM.PUT(base,elements); SYSTEM.PUT(base+SIZEOF(ADDRESS),base+header)
	END;
	FOR i := 0 TO count-1 DO SYSTEM.PUT(base+(i+2)*SIZEOF(ADDRESS),dimensions[count-1-i]) END;
	dest := SYSTEM.VAL(ANY,base)
END NewArray;

END Heaps.
