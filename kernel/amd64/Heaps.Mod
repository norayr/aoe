MODULE Heaps;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, M := KernelMutexes, Sys := LinuxAMD64Syscalls;

CONST Alignment = 16; ChunkBytes = 1024*1024; SmallLimit = 64*1024;
	FirstStride = 32; Classes = 13; (* 32 through 128 KiB *)
	Word = SIZEOF(ADDRESS);

TYPE Block = RECORD bytes: SIGNED64; next: BlockPtr END;
	BlockPtr = POINTER {UNSAFE, UNTRACED} TO Block;
	Chunk = RECORD next: ChunkPtr; mapping,stride,used: SIGNED64; class: SIGNED32 END;
	ChunkPtr = POINTER {UNSAFE, UNTRACED} TO Chunk;

CONST ChunkHeader = (SIZEOF(Chunk)+Alignment-1) DIV Alignment * Alignment;
	BlockHeader = SIZEOF(Block); (* two words: positive length, zero if free, negative if marked *)

VAR heapLock: M.Mutex;
	chunks: ChunkPtr; available: ARRAY Classes OF ChunkPtr; free: ARRAY Classes OF BlockPtr;
	lowest,highest: ADDRESS; pending: BlockPtr;

PROCEDURE Map(bytes: SIGNED64): ADDRESS;
VAR base: SIGNED64;
BEGIN
	base := Sys.Call6(9,0,bytes,3,22H,-1,0); (* mmap RW, private anonymous *)
	IF base < 0 THEN RETURN 0 END;
	RETURN base
END Map;

PROCEDURE Lock;
BEGIN IF M.Lock(heapLock) # 0 THEN HALT(105) END END Lock;

PROCEDURE Unlock;
BEGIN IF M.Unlock(heapLock) # 0 THEN HALT(105) END END Unlock;

PROCEDURE Zero(at: ADDRESS; bytes: SIGNED64);
CODE
	MOV RDI, [RBP + at]
	MOV RCX, [RBP + bytes]
	XOR EAX, EAX
	CLD
	REP STOSB
END Zero;

(* Like A2's Machine.ExpandHeap, acquire storage in larger extents. Keep
   equal-size cells together so candidate lookup needs no scan of blocks. *)
PROCEDURE Expand(mapping,stride: SIGNED64; class: SIGNED32): ChunkPtr;
VAR base: ADDRESS; chunk: ChunkPtr;
BEGIN
	base := Map(mapping); IF base = 0 THEN RETURN NIL END;
	chunk := SYSTEM.VAL(ChunkPtr,base);
	chunk.mapping := mapping; chunk.stride := stride; chunk.class := class;
	chunk.next := chunks; chunks := chunk;
	IF (lowest = 0) OR (base < lowest) THEN lowest := base END;
	IF base+mapping > highest THEN highest := base+mapping END;
	RETURN chunk
END Expand;

PROCEDURE Base(chunk: ChunkPtr): ADDRESS;
BEGIN RETURN SYSTEM.VAL(ADDRESS,chunk)+ChunkHeader END Base;

PROCEDURE Allocate(bytes: SIGNED64): ADDRESS;
VAR chunk: ChunkPtr; block: BlockPtr; addr: ADDRESS; stride: SIGNED64; class: SIGNED32;
BEGIN
	IF bytes > MAX(SIGNED64)-ChunkHeader-BlockHeader THEN RETURN 0 END;
	IF bytes > SmallLimit THEN
		chunk := Expand(ChunkHeader+BlockHeader+bytes,0,0);
		IF chunk = NIL THEN RETURN 0 END;
		addr := Base(chunk); chunk.used := 1; block := SYSTEM.VAL(BlockPtr,addr)
	ELSE
		stride := FirstStride; class := 0;
		WHILE stride < bytes+BlockHeader DO stride := stride*2; INC(class) END;
		block := free[class];
		IF block # NIL THEN
			free[class] := block.next; block.next := NIL;
			addr := SYSTEM.VAL(ADDRESS,block); Zero(addr+BlockHeader,bytes)
		ELSE
			chunk := available[class];
			IF (chunk = NIL) OR (chunk.used = (ChunkBytes-ChunkHeader) DIV stride) THEN
				chunk := Expand(ChunkBytes,stride,class);
				IF chunk = NIL THEN RETURN 0 END;
				available[class] := chunk
			END;
			addr := Base(chunk)+chunk.used*stride; INC(chunk.used);
			block := SYSTEM.VAL(BlockPtr,addr)
		END
	END;
	block.bytes := bytes;
	RETURN addr+BlockHeader
END Allocate;

(* Freestanding subset of the A2 Heaps ABI. The allocator's own headers are
   separate from the language-visible tags, dimensions, and object prefix. *)
PROCEDURE NewSys*(VAR p: ANY; bytes: SIGNED64; realtime: BOOLEAN);
VAR base: ADDRESS;
BEGIN
	p := NIL;
	IF realtime OR (bytes < 0) THEN RETURN END;
	IF bytes = 0 THEN bytes := 1 END;
	Lock; base := Allocate(bytes); Unlock;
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
   but leave the hosted heap block link zero. *)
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

(* Fox may emit A2's CopyRecord/CopyArray hooks for assignments containing
   references. The simple tag starts with the byte size; this collector
   only runs while mutators are stopped, so no marking barrier is needed. *)
PROCEDURE CopyRecord*(src,dest,tag: ADDRESS);
VAR bytes: SIGNED64;
BEGIN
	SYSTEM.GET(tag,bytes); SYSTEM.MOVE(src,dest,bytes)
END CopyRecord;

PROCEDURE CopyArray*(src,dest,tag: ADDRESS; elements: SIGNED64);
VAR bytes: SIGNED64;
BEGIN
	SYSTEM.GET(tag,bytes);
	IF (bytes < 0) OR (elements < 0) OR ((bytes > 0) & (elements > MAX(SIGNED64) DIV bytes)) THEN HALT(105) END;
	SYSTEM.MOVE(src,dest,bytes*elements)
END CopyArray;

(* Internal collector protocol. Acquire before parking workers, so none can
   be parked holding heapLock. Once they are parked, register all roots,
   then Finish before resuming them. Abort with Finish(FALSE) without scanning
   or reclaiming storage. Release only after the workers are resumed. *)
PROCEDURE BeginCollection*;
BEGIN Lock END BeginCollection;

PROCEDURE EndCollection*;
BEGIN Unlock END EndCollection;

(* A2's hosted Candidate validates against registered heap extents before
   dereferencing. Here a candidate can also point into a block (e.g. an
   open array's payload or an object's private thread descriptor). *)
PROCEDURE MarkCandidate*(value: ADDRESS);
VAR chunk: ChunkPtr; first,at: ADDRESS; offset: SIGNED64; block: BlockPtr;
BEGIN
	IF (value < lowest) OR (value >= highest) THEN RETURN END;
	chunk := chunks;
	WHILE chunk # NIL DO
		first := Base(chunk); offset := value-first;
		IF (offset >= 0) & (offset < chunk.mapping-ChunkHeader) THEN
			at := first;
			IF chunk.stride # 0 THEN
				IF offset DIV chunk.stride >= chunk.used THEN RETURN END;
				INC(at,(offset DIV chunk.stride)*chunk.stride)
			END;
			block := SYSTEM.VAL(BlockPtr,at);
			offset := value-at-BlockHeader;
			IF (block.bytes > 0) & (offset >= 0) & (offset < block.bytes) THEN
				block.bytes := -block.bytes; block.next := pending; pending := block
			END;
			RETURN
		END;
		chunk := chunk.next
	END
END MarkCandidate;

PROCEDURE MarkRange*(first,limit: ADDRESS);
VAR value: ADDRESS;
BEGIN
	IF (first >= limit) OR (limit-first < Word) THEN RETURN END;
	INC(first,(-first) MOD Word);
	WHILE first <= limit-Word DO
		SYSTEM.GET(first,value); MarkCandidate(value); INC(first,Word)
	END
END MarkRange;

PROCEDURE Drain;
VAR block: BlockPtr; at: ADDRESS;
BEGIN
	WHILE pending # NIL DO
		block := pending; pending := block.next; block.next := NIL;
		at := SYSTEM.VAL(ADDRESS,block)+BlockHeader;
		(* Simple Fox metadata has no pointer maps. Scan aligned words in
		   allocated storage, including internal object fields, conservatively. *)
		MarkRange(at,at-block.bytes)
	END
END Drain;

PROCEDURE Finish*(sweep: BOOLEAN): SIGNED64;
VAR chunk,previous,next: ChunkPtr; block: BlockPtr; at: ADDRESS; i,reclaimed: SIGNED64;
BEGIN
	IF sweep THEN Drain
	ELSE
		WHILE pending # NIL DO
			block := pending; pending := block.next; block.next := NIL; block.bytes := -block.bytes
		END;
		RETURN 0
	END;
	reclaimed := 0; previous := NIL; chunk := chunks;
	WHILE chunk # NIL DO
		at := Base(chunk); next := chunk.next;
		block := SYSTEM.VAL(BlockPtr,at);
		IF (chunk.stride = 0) & (block.bytes > 0) THEN
			IF Sys.Call3(11,SYSTEM.VAL(ADDRESS,chunk),chunk.mapping,0) # 0 THEN HALT(105) END;
			IF previous = NIL THEN chunks := next ELSE previous.next := next END;
			INC(reclaimed)
		ELSE
			FOR i := 0 TO chunk.used-1 DO
				block := SYSTEM.VAL(BlockPtr,at);
				IF block.bytes < 0 THEN block.bytes := -block.bytes
				ELSIF block.bytes > 0 THEN
					block.bytes := 0; block.next := free[chunk.class]; free[chunk.class] := block;
					INC(reclaimed)
				END;
				INC(at,chunk.stride)
			END;
			previous := chunk
		END;
		chunk := next
	END;
	RETURN reclaimed
END Finish;

END Heaps.
