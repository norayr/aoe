MODULE HeapRecordProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments;

TYPE Base = POINTER TO BaseDesc;
	BaseDesc = RECORD link: Base; value: SIGNED32 END;
	Child = POINTER TO ChildDesc;
	ChildDesc = RECORD (BaseDesc) tail: ARRAY 4097 OF CHAR END;

PROCEDURE Check*(CONST args: Args.List): SIGNED32;
VAR a, b: Base; c: Child;
BEGIN
	NEW(a); NEW(c);
	IF (a = NIL) OR (c = NIL) OR (a = c) THEN RETURN 1 END;
	IF (a.link # NIL) OR (c.link # NIL) OR (c.tail[4096] # 0X) THEN RETURN 2 END;
	a.link := c; c.link := a; c.tail[4096] := 'x'; c.value := 42;
	b := a.link;
	IF (a IS Child) OR ~(b IS Child) THEN RETURN 3 END;
	WITH b: Child DO
		IF (b.tail[4096] # 'x') OR (b.value # 42) OR (b.link # a) THEN RETURN 4 END
	ELSE RETURN 5
	END;
	RETURN 0
END Check;

END HeapRecordProbe.
