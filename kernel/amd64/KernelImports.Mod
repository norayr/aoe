MODULE KernelImports;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, H := KernelObjectHeaders, KernelIO;

(* Worklist for one trusted directory. Traverse imports iteratively, so the
   loader needs one header buffer and one open object regardless of depth. *)
TYPE ModuleName = ARRAY 128 OF CHAR;
	Queue* = RECORD
		names: ARRAY 128 OF ModuleName; count-, prefix: SIGNED32;
		path: ARRAY 4096 OF CHAR
	END;

PROCEDURE Init*(VAR q: Queue; rootPath: ADDRESS): BOOLEAN;
VAR i: SIGNED32; ch: CHAR;
BEGIN
	q.count := 1; q.prefix := 0;
	FOR i := 0 TO LEN(q.path)-1 DO
		SYSTEM.GET(rootPath+i,ch); q.path[i] := ch;
		IF ch = 0X THEN RETURN TRUE END;
		IF ch = '/' THEN q.prefix := i+1 END
	END;
	KernelIO.ErrorLine("plugin path too long"); RETURN FALSE
END Init;

PROCEDURE Path*(VAR q: Queue; index: SIGNED32): ADDRESS;
VAR i: SIGNED32;
BEGIN
	IF index # 0 THEN
		i := 0;
		WHILE q.names[index][i] # 0X DO
			IF q.prefix+i+6 > LEN(q.path) THEN RETURN 0 END;
			q.path[q.prefix+i] := q.names[index][i]; INC(i)
		END;
		i := q.prefix+i;
		q.path[i] := '.'; q.path[i+1] := 'O'; q.path[i+2] := 'b'; q.path[i+3] := 'j'; q.path[i+4] := 0X
	END;
	RETURN ADDRESS OF q.path[0]
END Path;

PROCEDURE Identifier(CONST h: H.Header; CONST name: H.Name; VAR text: ModuleName): BOOLEAN;
VAR i: SIGNED32; ch: CHAR;
BEGIN
	IF (name[1] # -1) OR ~H.Format(h,name,text) THEN RETURN FALSE END;
	i := 0;
	WHILE text[i] # 0X DO
		ch := text[i];
		IF ~(((ch >= 'A') & (ch <= 'Z')) OR ((ch >= 'a') & (ch <= 'z')) OR (ch = '_') OR
			((i > 0) & (ch >= '0') & (ch <= '9'))) THEN RETURN FALSE END;
		INC(i)
	END;
	RETURN i > 0
END Identifier;

PROCEDURE Discover*(VAR q: Queue; index: SIGNED32; CONST h: H.Header): BOOLEAN;
VAR i, j: SIGNED32; name: ModuleName;
BEGIN
	IF (h.offers.count # 1) OR ~Identifier(h,h.offers.entry[0],name) THEN
		KernelIO.ErrorLine("expected one named module per object"); RETURN FALSE
	END;
	IF index = 0 THEN q.names[0] := name
	ELSIF ~H.SegmentIs(h,h.offers.entry[0][0],q.names[index]) THEN
		KernelIO.ErrorLine("object does not offer the requested module:"); KernelIO.ErrorLine(q.names[index]); RETURN FALSE
	END;
	FOR i := 0 TO h.requires.count-1 DO
		IF ~Identifier(h,h.requires.entry[i],name) THEN KernelIO.ErrorLine("invalid import name"); RETURN FALSE END;
		IF ~H.SegmentIs(h,h.requires.entry[i][0],"SYSTEM") & ~H.SegmentIs(h,h.requires.entry[i][0],"system") THEN
			j := 0;
			WHILE (j < q.count) & ~H.SegmentIs(h,h.requires.entry[i][0],q.names[j]) DO INC(j) END;
			IF j = q.count THEN
				IF j = LEN(q.names) THEN KernelIO.ErrorLine("plugin import limit exceeded"); RETURN FALSE END;
				q.names[j] := name; INC(q.count)
			END
		END
	END;
	RETURN TRUE
END Discover;

PROCEDURE Missing*(CONST q: Queue; index: SIGNED32);
BEGIN
	IF index = 0 THEN KernelIO.ErrorLine("cannot open plugin object")
	ELSE KernelIO.ErrorLine("cannot open imported module:"); KernelIO.ErrorLine(q.names[index]) END
END Missing;

END KernelImports.
