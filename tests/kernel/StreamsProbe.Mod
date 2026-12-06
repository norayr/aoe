MODULE StreamsProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Streams, Sys := LinuxAMD64Syscalls;

PROCEDURE Check(): SIGNED32;
VAR b: Streams.Buffer; w: Streams.Writer; r: Streams.StringReader;
	text: ARRAY 32 OF CHAR; one: ARRAY 1 OF CHAR; real: FLOAT64; value: SIGNED64; i: SIGNED32;
BEGIN
	NEW(b,16); IF b = NIL THEN RETURN 1 END;
	w := b.GetWriter(); IF w = NIL THEN RETURN 2 END;
	w.Date822(-1,126*512+12*32+5,-1); w.Char(0X);
	w.FloatFix(12.5,0,1,0); w.Char(' ');
	w.RawInt64(-123456789012345); w.Char(0X);
	FOR i := 1 TO 5000 DO w.Char('x') END;
	w.Update;
	IF (w.res # Streams.Ok) OR (b.GetLength() < 5000) THEN RETURN 3 END;
	r := b.GetReader(); IF r = NIL THEN RETURN 4 END;
	r.RawString(text);
	IF text # ' 5 Dec 2026' THEN RETURN 5 END;
	IF ~r.GetReal(real) OR (real # 12.5) OR (r.Get() # ' ') THEN RETURN 6 END;
	r.RawInt64(value); IF (value # -123456789012345) OR (r.Get() # 0X) THEN RETURN 7 END;
	FOR i := 1 TO 5000 DO IF r.Get() # 'x' THEN RETURN 8 END END;
	IF r.Get() # 0X THEN RETURN 9 END;
	one[0] := 'Z'; Streams.OpenStringReader(r,one);
	IF (r.Get() # 'Z') OR (r.Get() # 0X) OR (r.res # Streams.EOF) THEN RETURN 10 END;
	RETURN 0
END Check;

(* KernelArguments captures argv and falls through the static @BodyStubs,
   so RealConversions and Streams are initialized before this body. *)
BEGIN Sys.ExitThread(Check()) END StreamsProbe.
