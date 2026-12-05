MODULE HeapArrayProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments;

TYPE ByteArray = POINTER TO ARRAY OF CHAR;
	Matrix = POINTER TO ARRAY OF ARRAY OF SIGNED32;

PROCEDURE Check*(CONST args: Args.List): SIGNED32;
VAR a, b: ByteArray; m: Matrix; raw: ANY; base: ADDRESS; byte: UNSIGNED8; n: SIGNED32;
BEGIN
	n := SIGNED32(args.count) + 8193;
	NEW(a,n); NEW(b,n);
	IF (a = NIL) OR (b = NIL) OR (a = b) THEN RETURN 1 END;
	IF (LEN(a^) # n) OR (LEN(b^) # n) THEN RETURN 2 END;
	IF (a[0] # 0X) OR (a[n-1] # 0X) THEN RETURN 3 END;
	a[0] := 'a'; a[n-1] := 'z';
	IF (b[0] # 0X) OR (b[n-1] # 0X) THEN RETURN 4 END;
	NEW(m,3,7);
	IF (m = NIL) OR (LEN(m^,0) # 3) OR (LEN(m^,1) # 7) THEN RETURN 5 END;
	m[2,6] := 42;
	IF (m[0,0] # 0) OR (m[2,6] # 42) OR (a[n-1] # 'z') THEN RETURN 6 END;
	NEW(m,0,7);
	IF (m = NIL) OR (LEN(m^,0) # 0) OR (LEN(m^,1) # 7) THEN RETURN 7 END;
	SYSTEM.NEW(raw,SIGNED64(n));
	IF raw = NIL THEN RETURN 8 END;
	base := SYSTEM.VAL(ADDRESS,raw);
	SYSTEM.GET(base+n-1,byte);
	IF byte # 0 THEN RETURN 9 END;
	RETURN 0
END Check;

END HeapArrayProbe.
