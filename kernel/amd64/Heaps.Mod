MODULE Heaps;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Sys := LinuxAMD64Syscalls;

(* Freestanding subset of the A2 Heaps ABI. Unlike source/Heaps.Mod this
   allocator installs no GC headers. Anonymous mappings are zero-filled,
   aligned, and live until process exit. *)
PROCEDURE NewSys*(VAR p: ANY; bytes: SIGNED64; realtime: BOOLEAN);
VAR base: SIGNED64;
BEGIN
	p := NIL;
	IF realtime OR (bytes < 0) THEN RETURN END;
	IF bytes = 0 THEN bytes := 1 END;
	base := Sys.Call6(9,0,bytes,3,22H,-1,0); (* mmap RW, private anonymous *)
	IF base >= 0 THEN p := SYSTEM.VAL(ANY,base) END
END NewSys;

(* Match A2's NewArray layout: two words before the dimension table and
   lengths reversed from the order Fox placed them on the call stack. *)
PROCEDURE NewArray*(CONST dimensions: ARRAY OF SIGNED64; tag: ADDRESS; staticElements,elementSize: SIGNED64; VAR dest: ANY);
VAR count,header,bytes,i,length: SIGNED64; base: ADDRESS;
BEGIN
	dest := NIL; count := LEN(dimensions);
	IF (tag # 0) OR (staticElements <= 0) OR (elementSize < 0) OR (count > MAX(SIGNED64) DIV SIZEOF(ADDRESS)-2) THEN RETURN END;
	header := (count+2)*SIZEOF(ADDRESS);
	IF elementSize > (MAX(SIGNED64)-header) DIV staticElements THEN RETURN END;
	bytes := staticElements*elementSize;
	FOR i := 0 TO count-1 DO
		length := dimensions[i]; IF length < 0 THEN RETURN END;
		IF (length > 0) & (bytes > (MAX(SIGNED64)-header) DIV length) THEN RETURN END;
		bytes := bytes*length
	END;
	NewSys(dest,header+bytes,FALSE); IF dest = NIL THEN RETURN END;
	base := SYSTEM.VAL(ADDRESS,dest);
	FOR i := 0 TO count-1 DO SYSTEM.PUT(base+(i+2)*SIZEOF(ADDRESS),dimensions[count-1-i]) END
END NewArray;

END Heaps.
