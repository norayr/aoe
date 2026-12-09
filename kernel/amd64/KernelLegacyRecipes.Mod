MODULE KernelLegacyRecipes;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Based on the recipe syntax of A2 System.DoCommands and RemoveComments. *)

IMPORT SYSTEM, Args := KernelArguments, Files := KernelShellFiles;

TYPE Reader* = RECORD
	file: Files.Reader; fromFile,first,pending: BOOLEAN;
	args: Args.List; word,offset: SIGNED64; next: CHAR
END;

PROCEDURE Open*(VAR r: Reader; path: ADDRESS): BOOLEAN;
BEGIN
	r.fromFile := TRUE; r.first := TRUE; r.pending := FALSE;
	RETURN Files.Open(r.file,path) >= 0
END Open;

PROCEDURE Arguments*(VAR r: Reader; CONST args: Args.List);
BEGIN
	r.fromFile := FALSE; r.first := TRUE; r.pending := FALSE;
	r.args := args; r.word := 0; r.offset := 0
END Arguments;

PROCEDURE Close*(CONST r: Reader): BOOLEAN;
BEGIN RETURN ~r.fromFile OR Files.Close(r.file) END Close;

PROCEDURE Take(VAR r: Reader; VAR ch: CHAR): SIGNED32;
BEGIN
	IF r.pending THEN ch := r.next; r.pending := FALSE; RETURN 1 END;
	IF r.fromFile THEN RETURN Files.Byte(r.file,ch) END;
	IF r.word >= r.args.count THEN RETURN 0 END;
	SYSTEM.GET(Args.Item(r.args,r.word)+r.offset,ch);
	IF ch # 0X THEN INC(r.offset); RETURN 1 END;
	INC(r.word); r.offset := 0;
	IF r.word >= r.args.count THEN RETURN 0 END;
	ch := ' '; RETURN 1
END Take;

(* Return 1 for a command, 0 at EOF or an empty tilde segment, -1 on
   read error, and -2 for malformed or overlong command text. Tildes
   delimit commands even in quotes, matching System.DoCommands. *)
PROCEDURE Next*(VAR r: Reader; VAR command: ARRAY OF CHAR): SIGNED32;
VAR n,level,state: SIGNED32; ch,peek: CHAR;
	PROCEDURE Add(ch: CHAR): BOOLEAN;
	BEGIN
		IF (n = 0) & (ch <= ' ') THEN RETURN TRUE END;
		IF n >= LEN(command)-1 THEN RETURN FALSE END;
		command[n] := ch; INC(n); RETURN TRUE
	END Add;
BEGIN
	n := 0; level := 0;
	LOOP
		state := Take(r,ch);
		IF state < 0 THEN RETURN state END;
		IF state = 0 THEN IF level # 0 THEN RETURN -2 END; EXIT END;
		IF ch = 0X THEN RETURN -2 END;
		IF (ch = '(') OR ((ch = '*') & (level > 0)) THEN
			state := Take(r,peek);
			IF state < 0 THEN RETURN state END;
			IF state > 0 THEN
				IF (ch = '(') & (peek = '*') THEN
					IF level = MAX(SIGNED32) THEN RETURN -2 END;
					INC(level); IF ~Add(' ') THEN RETURN -2 END; ch := ' '
				ELSIF (ch = '*') & (peek = ')') THEN
					DEC(level); IF ~Add(' ') THEN RETURN -2 END; ch := ' '
				ELSE r.pending := TRUE; r.next := peek
				END
			END
		END;
		IF level > 0 THEN ch := ' ' END;
		IF r.first & (ch > ' ') THEN
			r.first := FALSE;
			IF ch = '#' THEN
				REPEAT state := Take(r,ch) UNTIL (state <= 0) OR (ch = 0DX) OR (ch = 0AX) OR (ch = 0X);
				IF state <= 0 THEN RETURN state END;
				IF ch = 0X THEN RETURN -2 END
			END
		END;
		IF ch = '~' THEN EXIT END;
		IF ~Add(ch) THEN RETURN -2 END
	END;
	WHILE (n > 0) & (command[n-1] <= ' ') DO DEC(n) END;
	command[n] := 0X;
	IF n = 0 THEN RETURN 0 ELSE RETURN 1 END
END Next;

END KernelLegacyRecipes.
