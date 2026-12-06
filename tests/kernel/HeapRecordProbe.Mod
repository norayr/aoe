MODULE HeapRecordProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments;

TYPE Base = POINTER TO BaseDesc;
	BaseDesc = RECORD link: Base; value: SIGNED32 END;
	Child = POINTER TO ChildDesc;
	ChildDesc = RECORD (BaseDesc) tail: ARRAY 4097 OF CHAR END;
	Links = POINTER TO ARRAY OF Base;
	Rows = POINTER TO ARRAY OF ARRAY 3 OF BaseDesc;
	Pair = ARRAY 2 OF Base;
	Holder = POINTER TO RECORD item: BaseDesc; pair: Pair END;

PROCEDURE Check*(CONST args: Args.List): SIGNED32;
VAR a, b: Base; c: Child; links: Links; rows: Rows; x,y: Holder; n: SIGNED32;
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
	n := SIGNED32(args.count)+513;
	NEW(links,n);
	IF (links = NIL) OR (LEN(links^) # n) THEN RETURN 6 END;
	IF (links[0] # NIL) OR (links[n-1] # NIL) THEN RETURN 7 END;
	links[n-1] := c; IF ~(links[n-1] IS Child) THEN RETURN 8 END;
	NEW(rows,n);
	IF (rows = NIL) OR (LEN(rows^) # n) OR (LEN(rows^,1) # 3) THEN RETURN 9 END;
	IF (rows[0,0].link # NIL) OR (rows[n-1,2].link # NIL) THEN RETURN 10 END;
	rows[n-1,2].link := links[n-1]; rows[n-1,2].value := 42;
	IF (rows[n-1,2].link # c) OR (rows[n-1,2].value # 42) OR (rows[n-1,1].value # 0) THEN RETURN 11 END;
	NEW(x); NEW(y); IF (x = NIL) OR (y = NIL) THEN RETURN 12 END;
	x.item.link := c; x.item.value := 17; x.pair[0] := a; x.pair[1] := c;
	y.item := x.item; y.pair := x.pair;
	IF (y.item.link # c) OR (y.item.value # 17) OR (y.pair[0] # a) OR (y.pair[1] # c) THEN RETURN 13 END;
	RETURN 0
END Check;

END HeapRecordProbe.
