MODULE Texts IN POLPO;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments IN A2;

(* Command-argument subset of polpo's Texts API, as documented in its
   programming.md. The shell has already parsed each word; do not tokenize it
   a second time. No text storage, display, or font services are needed. *)
TYPE Reader* = RECORD index: SIGNED64 END;

PROCEDURE OpenArgs*(VAR r: Reader);
BEGIN r.index := 0 END OpenArgs;

(* Consume one operand, even when it does not fit. On overflow leave a
   terminated prefix; at end of input leave an empty string. *)
PROCEDURE Arg*(VAR r: Reader; VAR s: ARRAY OF CHAR): BOOLEAN;
VAR word: ADDRESS; i: SIGNED64; ch: CHAR;
BEGIN
	word := Args.CurrentItem(r.index);
	IF word # 0 THEN INC(r.index) END;
	IF LEN(s) = 0 THEN RETURN FALSE END;
	IF word = 0 THEN s[0] := 0X; RETURN FALSE END;
	i := 0;
	WHILE i < LEN(s)-1 DO
		SYSTEM.GET(word+i,ch); s[i] := ch;
		IF ch = 0X THEN RETURN TRUE END;
		INC(i)
	END;
	s[i] := 0X; SYSTEM.GET(word+i,ch); RETURN ch = 0X
END Arg;

END Texts.
