MODULE TextArgsProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Texts IN POLPO, KernelIO;

PROCEDURE Print*;
VAR r: Texts.Reader; word: ARRAY 256 OF CHAR; ignored: SIGNED64;
BEGIN
	Texts.OpenArgs(r);
	WHILE Texts.Arg(r,word) DO ignored := KernelIO.WriteLine(1,word) END
END Print;

(* Expect: exactly fits, too long, and empty. Readers are independent, and
   restarting a reader does not consume words globally. *)
PROCEDURE Check*(CONST args: Args.List): SIGNED32;
VAR a,b: Texts.Reader; word: ARRAY 4 OF CHAR;
	PROCEDURE Is(x,y,z: CHAR): BOOLEAN;
	BEGIN RETURN (word[0] = x) & (word[1] = y) & (word[2] = z) & (word[3] = 0X) END Is;
BEGIN
	IF args.count # 3 THEN RETURN 1 END;
	Texts.OpenArgs(a); Texts.OpenArgs(b);
	IF ~Texts.Arg(a,word) OR ~Is('f','i','t') THEN RETURN 2 END;
	IF Texts.Arg(a,word) OR ~Is('l','o','n') THEN RETURN 3 END;
	IF ~Texts.Arg(b,word) OR ~Is('f','i','t') THEN RETURN 4 END;
	IF ~Texts.Arg(a,word) OR (word[0] # 0X) THEN RETURN 5 END;
	word[0] := 'x'; IF Texts.Arg(a,word) OR (word[0] # 0X) THEN RETURN 6 END;
	Texts.OpenArgs(a); IF ~Texts.Arg(a,word) OR ~Is('f','i','t') THEN RETURN 7 END;
	RETURN 0
END Check;

END TextArgsProbe.
