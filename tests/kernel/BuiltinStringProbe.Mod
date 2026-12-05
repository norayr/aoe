MODULE BuiltinStringProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments;

(* These are language operations, not explicit imports of Builtins. *)
PROCEDURE Compare(CONST left,right: ARRAY OF CHAR): SIGNED32;
BEGIN
	IF left < right THEN RETURN -1 ELSIF left > right THEN RETURN 1 END;
	RETURN 0
END Compare;

PROCEDURE Check*(CONST args: Args.List): SIGNED32;
VAR word: ARRAY 6 OF CHAR; short: ARRAY 3 OF CHAR;
BEGIN
	word := "alpha"; COPY(word,short);
	IF Compare(word,"alpha") # 0 THEN RETURN 1 END;
	IF Compare(short,"al") # 0 THEN RETURN 2 END;
	IF Compare(short,word) # -1 THEN RETURN 3 END;
	IF Compare(word,short) # 1 THEN RETURN 4 END;
	COPY("",word); IF Compare(word,"") # 0 THEN RETURN 5 END;
	RETURN 0
END Check;

END BuiltinStringProbe.
