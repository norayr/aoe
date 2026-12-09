MODULE KernelImports;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, H := KernelObjectHeaders, Exports := KernelRuntimeExports, KernelIO;

(* Worklist for one trusted directory. Traverse imports iteratively, so the
   loader needs one header buffer and one open object regardless of depth. *)
CONST MaxModules* = 128;
TYPE ModuleName = ARRAY 128 OF CHAR;
	Order* = ARRAY MaxModules OF SIGNED32;
	Queue* = RECORD
		names-: ARRAY MaxModules OF ModuleName; count-, prefix: SIGNED32;
		loaded: ARRAY MaxModules OF BOOLEAN;
		imports: ARRAY MaxModules, MaxModules OF UNSIGNED8; degree: Order;
		path: ARRAY 4096 OF CHAR
	END;

PROCEDURE Init*(VAR q: Queue; rootPath: ADDRESS): BOOLEAN;
VAR i: SIGNED32; ch: CHAR;
BEGIN
	q.count := 0; q.prefix := 0;
	FOR i := 0 TO MaxModules-1 DO q.loaded[i] := FALSE; q.degree[i] := 0 END;
	IF rootPath = 0 THEN RETURN TRUE END; (* explicit file list *)
	q.count := 1;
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
VAR i: SIGNED32; ch: CHAR; first, qualified: BOOLEAN;
BEGIN
	IF (name[1] # -1) OR ~H.Format(h,name,text) THEN RETURN FALSE END;
	(* Fox flattens MODULE Name IN Context into the single module name
	   Context-Name. Both parts must still be identifiers, not a path. *)
	i := 0; first := TRUE; qualified := FALSE;
	WHILE text[i] # 0X DO
		ch := text[i];
		IF (ch = '-') & ~first & ~qualified THEN
			first := TRUE; qualified := TRUE
		ELSIF ((ch >= 'A') & (ch <= 'Z')) OR ((ch >= 'a') & (ch <= 'z')) OR (ch = '_') OR
			(~first & (ch >= '0') & (ch <= '9')) THEN first := FALSE
		ELSE RETURN FALSE END;
		INC(i)
	END;
	RETURN ~first
END Identifier;

PROCEDURE Intern(VAR q: Queue; CONST name: ModuleName): SIGNED32;
VAR j: SIGNED32;
	PROCEDURE Equal(CONST a,b: ModuleName): BOOLEAN;
	VAR k: SIGNED32;
	BEGIN k := 0; WHILE a[k] = b[k] DO IF a[k] = 0X THEN RETURN TRUE END; INC(k) END; RETURN FALSE END Equal;
BEGIN
	j := 0; WHILE (j < q.count) & ~Equal(q.names[j],name) DO INC(j) END;
	IF j = q.count THEN
		IF j = MaxModules THEN KernelIO.ErrorLine("plugin import limit exceeded"); RETURN -1 END;
		q.names[j] := name; INC(q.count)
	END;
	RETURN j
END Intern;

(* expected = -1 for an explicit path. A discovered path must offer exactly
   the module requested. Retain header order, as in Modules.Initialize. *)
PROCEDURE Record*(VAR q: Queue; expected: SIGNED32; CONST h: H.Header; VAR index: SIGNED32): BOOLEAN;
VAR i, j, k: SIGNED32; name: ModuleName;
BEGIN
	IF (h.offers.count # 1) OR ~Identifier(h,h.offers.entry[0],name) THEN
		KernelIO.ErrorLine("expected one named module per object"); RETURN FALSE
	END;
	IF expected = 0 THEN q.names[0] := name END;
	IF (expected >= 0) & ~H.SegmentIs(h,h.offers.entry[0][0],q.names[expected]) THEN
		KernelIO.ErrorLine("object does not offer the requested module:"); KernelIO.ErrorLine(q.names[expected]); RETURN FALSE
	END;
	IF Exports.Resident(h,h.offers.entry[0][0]) THEN KernelIO.ErrorLine("cannot replace resident module:"); KernelIO.ErrorLine(name); RETURN FALSE END;
	index := Intern(q,name); IF index < 0 THEN RETURN FALSE END;
	IF q.loaded[index] THEN KernelIO.ErrorLine("duplicate module"); RETURN FALSE END;
	q.loaded[index] := TRUE;
	FOR i := 0 TO h.requires.count-1 DO
		IF ~Identifier(h,h.requires.entry[i],name) THEN KernelIO.ErrorLine("invalid import name"); RETURN FALSE END;
		IF ~H.SegmentIs(h,h.requires.entry[i][0],"SYSTEM") & ~H.SegmentIs(h,h.requires.entry[i][0],"system") &
			~Exports.Resident(h,h.requires.entry[i][0]) THEN
			j := Intern(q,name); IF j < 0 THEN RETURN FALSE END;
			k := 0; WHILE (k < q.degree[index]) & (q.imports[index,k] # j) DO INC(k) END;
			IF k = q.degree[index] THEN
				q.imports[index,k] := UNSIGNED8(j); INC(q.degree[index])
			END
		END
	END;
	RETURN TRUE
END Record;

(* A retained import is already initialized, but its dependency edges
   still belong to this closure (e.g. fixups to a transitive type tag). *)
PROCEDURE Reuse*(VAR q: Queue; index: SIGNED32; CONST source: Queue; original: SIGNED32): BOOLEAN;
VAR i,j: SIGNED32;
BEGIN
	ASSERT((index > 0) & (index < q.count) & ~q.loaded[index]);
	FOR i := 0 TO source.degree[original]-1 DO
		j := Intern(q,source.names[source.imports[original,i]]);
		IF j < 0 THEN RETURN FALSE END;
		q.imports[index,i] := UNSIGNED8(j)
	END;
	q.degree[index] := source.degree[original]; q.loaded[index] := TRUE;
	RETURN TRUE
END Reuse;

PROCEDURE InitOrder*(CONST q: Queue; VAR order: Order): BOOLEAN;
VAR state: Order; count, i: SIGNED32;
	PROCEDURE Visit(index: SIGNED32): BOOLEAN;
	VAR j: SIGNED32;
	BEGIN
		IF state[index] = 2 THEN RETURN TRUE END;
		IF state[index] = 1 THEN KernelIO.ErrorLine("cyclic module imports"); RETURN FALSE END;
		IF ~q.loaded[index] THEN KernelIO.ErrorLine("missing imported module:"); KernelIO.ErrorLine(q.names[index]); RETURN FALSE END;
		state[index] := 1;
		FOR j := 0 TO q.degree[index]-1 DO IF ~Visit(q.imports[index,j]) THEN RETURN FALSE END END;
		state[index] := 2; order[count] := index; INC(count); RETURN TRUE
	END Visit;
BEGIN
	count := 0;
	FOR i := 0 TO q.count-1 DO state[i] := 0 END;
	FOR i := 0 TO q.count-1 DO IF ~Visit(i) THEN RETURN FALSE END END;
	RETURN TRUE
END InitOrder;

PROCEDURE Missing*(CONST q: Queue; index: SIGNED32);
BEGIN
	IF index = 0 THEN KernelIO.ErrorLine("cannot open plugin object")
	ELSE KernelIO.ErrorLine("cannot open imported module:"); KernelIO.ErrorLine(q.names[index]) END
END Missing;

END KernelImports.
