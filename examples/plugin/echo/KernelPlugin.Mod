MODULE KernelPlugin;
(* SPDX-License-Identifier: GPL-3.0-only *)
IMPORT SYSTEM, Args := KernelArguments, KernelIO;

(* Print one operand per line so empty words and word boundaries are visible.
   Item borrows the original NUL-terminated bytes for the duration of Command. *)
PROCEDURE Command*(CONST args: Args.List): SIGNED32;
VAR i: SIGNED64; text: ADDRESS; ch: CHAR; buf: ARRAY 256 OF CHAR; n: SIGNED32;
BEGIN
	FOR i := 0 TO args.count-1 DO
		text := Args.Item(args,i); n := 0;
		LOOP
			SYSTEM.GET(text,ch); IF ch = 0X THEN EXIT END;
			buf[n] := ch; INC(n); INC(text);
			IF n = LEN(buf) THEN
				IF KernelIO.WriteAll(1,buf,n) # 0 THEN RETURN 1 END;
				n := 0
			END
		END;
		buf[n] := 0X; IF KernelIO.WriteLine(1,buf) # 0 THEN RETURN 1 END
	END;
	RETURN 0
END Command;

END KernelPlugin.
