MODULE KernelCommandLine;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, B := KernelBuiltinNames, R := KernelRedirection, KernelIO;

CONST MaxStages* = 16; MaxWords* = 64;
(* spelling parallels args for commands that read the original shell text.
   A missing spelling points callers back to the literal argv word. *)
TYPE Stage* = RECORD name*: ADDRESS; args*, spelling*: Args.List; files*: R.Files; fromArgv*: BOOLEAN END;
	Storage* = RECORD
		text, raw: ARRAY 4096 OF CHAR; words, spellings: ARRAY MaxWords OF ADDRESS;
		stages*: ARRAY MaxStages OF Stage; count-: SIGNED32; background-: BOOLEAN
	END;

PROCEDURE IsExit*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,"exit") OR Args.Matches(name,"quit") END IsExit;

PROCEDURE IsWait*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,"wait") OR Args.Matches(name,B.Wait) END IsWait;

PROCEDURE IsSource*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,B.Source) OR Args.Matches(name,"source") END IsSource;

PROCEDURE IsBatch*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,"batch") OR Args.Matches(name,B.Start) END IsBatch;

PROCEDURE IsRunFile*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,B.RunFile) END IsRunFile;

PROCEDURE IsAlias*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,"alias") OR Args.Matches(name,B.Alias) END IsAlias;

PROCEDURE IsUnalias*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,"unalias") OR Args.Matches(name,B.Unalias) END IsUnalias;

PROCEDURE IsLoad*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,"loadalias") OR Args.Matches(name,B.LoadAliases) END IsLoad;

PROCEDURE IsSave*(name: ADDRESS): BOOLEAN;
BEGIN RETURN Args.Matches(name,"savealias") OR Args.Matches(name,B.SaveAliases) END IsSave;

PROCEDURE IsLegacy*(name: ADDRESS): BOOLEAN;
BEGIN
	#IF KERNEL_WIDE_SHELL THEN
	RETURN Args.Matches(name,B.DoFile) OR Args.Matches(name,B.DoCommands)
	#ELSE
	RETURN FALSE
	#END
END IsLegacy;

PROCEDURE Stateful*(name: ADDRESS): BOOLEAN;
BEGIN RETURN IsExit(name) OR IsWait(name) OR IsSource(name) OR IsBatch(name) OR IsRunFile(name) OR
	IsAlias(name) OR IsUnalias(name) OR IsLoad(name) OR IsSave(name) OR IsLegacy(name)
END Stateful;

(* Parse one pipeline, optionally ending in &; each stage borrows storage.
   Keep both the original word spelling and the decoded value. Outside
   quotes, blanks delimit words. Never dispatch a partial or truncated line. *)
PROCEDURE ParseMode(line: ADDRESS; legacy: BOOLEAN; VAR storage: Storage): BOOLEAN;
VAR at, out, count, start, first, rawStart, rawOut, i: SIGNED32; quote, ch, pending, peek: CHAR; files: R.Files;
	PROCEDURE Finish(): BOOLEAN;
	VAR j: SIGNED32;
	BEGIN
		IF start < 0 THEN RETURN TRUE END;
		IF pending = 0X THEN
			IF count = LEN(storage.words) THEN KernelIO.ErrorLine("kernelcli: too many words"); RETURN FALSE END;
			storage.words[count] := ADDRESS OF storage.text[start];
			storage.spellings[count] := ADDRESS OF storage.raw[rawOut]; INC(count);
			FOR j := rawStart TO at-1 DO SYSTEM.GET(line+j,storage.raw[rawOut]); INC(rawOut) END;
			storage.raw[rawOut] := 0X; INC(rawOut)
		ELSIF start = out THEN KernelIO.ErrorLine("kernelcli: empty redirection filename"); RETURN FALSE
		ELSIF pending = '<' THEN files.input := ADDRESS OF storage.text[start]
		ELSE files.output := ADDRESS OF storage.text[start] END;
		storage.text[out] := 0X; INC(out); start := -1; pending := 0X; RETURN TRUE
	END Finish;

	PROCEDURE EndStage(pipe: BOOLEAN): BOOLEAN;
	VAR name: ADDRESS;
	BEGIN
		IF pending # 0X THEN KernelIO.ErrorLine("kernelcli: expected a redirection filename"); RETURN FALSE END;
		IF count = first THEN KernelIO.ErrorLine("kernelcli: expected a command"); RETURN FALSE END;
		IF ((files.input # 0) & (storage.count # 0)) OR ((files.output # 0) & pipe) THEN
			KernelIO.ErrorLine("kernelcli: pipeline conflicts with redirection"); RETURN FALSE
		END;
		name := storage.words[first];
		IF storage.count = LEN(storage.stages) THEN KernelIO.ErrorLine("kernelcli: too many pipeline stages"); RETURN FALSE END;
		storage.stages[storage.count].name := name;
		Args.WordRange(storage.words,first+1,count-first-1,storage.stages[storage.count].args);
		Args.WordRange(storage.spellings,first+1,count-first-1,storage.stages[storage.count].spelling);
		storage.stages[storage.count].files := files; storage.stages[storage.count].fromArgv := FALSE; INC(storage.count);
		first := count; files.input := 0; files.output := 0; files.append := FALSE; RETURN TRUE
	END EndStage;
BEGIN
	at := 0; out := 0; count := 0; quote := 0X; start := -1; pending := 0X;
	first := 0; rawOut := 0; storage.count := 0; storage.background := FALSE;
	files.input := 0; files.output := 0; files.append := FALSE;
	LOOP
		SYSTEM.GET(line+at, ch);
		IF ch = 0X THEN EXIT END;
		IF at >= LEN(storage.text)-1 THEN KernelIO.ErrorLine("kernelcli: command too long"); RETURN FALSE END;
		IF ~legacy & ((ch = 0AX) OR (ch = 0DX)) THEN KernelIO.ErrorLine("kernelcli: expected a single line"); RETURN FALSE END;
		IF storage.background THEN
			IF (ch # ' ') & (ch # 09X) THEN KernelIO.ErrorLine("kernelcli: expected end of line after &"); RETURN FALSE END
		ELSIF (quote = 0X) & ((ch = ' ') OR (ch = 09X) OR
			(legacy & ((ch = 0DX) OR (ch = 0AX) OR ((ch = ';') & (count = 0)))) OR
			(~legacy & ((ch = '<') OR (ch = '>') OR (ch = '|') OR (ch = '&')))) THEN
			IF ~Finish() THEN RETURN FALSE END;
			IF ch = '|' THEN IF ~EndStage(TRUE) THEN RETURN FALSE END
			ELSIF ch = '&' THEN storage.background := TRUE
			ELSIF (ch = '<') OR (ch = '>') THEN
				IF count = first THEN KernelIO.ErrorLine("kernelcli: expected a command before redirection"); RETURN FALSE END;
				IF pending # 0X THEN KernelIO.ErrorLine("kernelcli: expected a redirection filename"); RETURN FALSE END;
				IF ((ch = '<') & (files.input # 0)) OR ((ch = '>') & (files.output # 0)) THEN
					KernelIO.ErrorLine("kernelcli: duplicate redirection"); RETURN FALSE
				END;
				pending := ch;
				IF ch = '>' THEN
					SYSTEM.GET(line+at+1,peek); IF peek = '>' THEN
						IF at+1 >= LEN(storage.text)-1 THEN KernelIO.ErrorLine("kernelcli: command too long"); RETURN FALSE END;
						INC(at); files.append := TRUE
					END
				END
			END
		ELSE
			IF start < 0 THEN start := out; rawStart := at END;
			IF (quote # 0X) & (ch = quote) THEN quote := 0X
			ELSIF (quote = 0X) & ((ch = 22X) OR (ch = 27X)) THEN quote := ch
			ELSIF ~legacy & (quote = 0X) & (ch = ';') THEN
				KernelIO.ErrorLine("kernelcli: unsupported command operator"); RETURN FALSE
			ELSE storage.text[out] := ch; INC(out) END
		END;
		INC(at)
	END;
	IF quote # 0X THEN KernelIO.ErrorLine("kernelcli: unterminated quote"); RETURN FALSE END;
	IF ~Finish() THEN RETURN FALSE END;
	IF ~EndStage(FALSE) THEN RETURN FALSE END;
	FOR i := 0 TO storage.count-1 DO
		IF (storage.background OR (storage.count # 1)) & Stateful(storage.stages[i].name) THEN
			KernelIO.ErrorLine("kernelcli: session commands cannot be piped or backgrounded"); RETURN FALSE
		END
	END;
	RETURN TRUE
END ParseMode;

PROCEDURE Parse*(line: ADDRESS; VAR storage: Storage): BOOLEAN;
BEGIN RETURN ParseMode(line,FALSE,storage) END Parse;

PROCEDURE ParseLegacy*(line: ADDRESS; VAR storage: Storage): BOOLEAN;
BEGIN RETURN ParseMode(line,TRUE,storage) END ParseLegacy;

END KernelCommandLine.
