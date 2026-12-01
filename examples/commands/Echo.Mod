MODULE Echo;
(* SPDX-License-Identifier: GPL-3.0-only *)
IMPORT SYSTEM, Args := KernelArguments, KernelIO;

(* Print one borrowed NUL-terminated word, including a blank line for an
   empty operand. Stream long words without truncating them. *)
PROCEDURE Word*(text: ADDRESS): BOOLEAN;
VAR ch: CHAR; buf: ARRAY 256 OF CHAR; n: SIGNED32;
BEGIN
	n := 0;
	LOOP
		SYSTEM.GET(text,ch); IF ch = 0X THEN EXIT END;
		buf[n] := ch; INC(n); INC(text);
		IF n = LEN(buf) THEN
			IF KernelIO.WriteAll(1,buf,n) # 0 THEN RETURN FALSE END;
			n := 0
		END;
	END;
	buf[n] := 0X; RETURN KernelIO.WriteLine(1,buf) = 0
END Word;

PROCEDURE Run*(CONST args: Args.List): SIGNED32;
VAR i: SIGNED64;
BEGIN
	FOR i := 0 TO args.count-1 DO IF ~Word(Args.Item(args,i)) THEN RETURN 1 END END;
	RETURN 0
END Run;

END Echo.
