MODULE KernelCommandLine;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, R := KernelRedirection, KernelIO;

CONST MaxStages* = 16;
TYPE Stage* = RECORD name*: ADDRESS; args*: Args.List; files*: R.Files END;
	Storage* = RECORD
		text: ARRAY 4096 OF CHAR; words: ARRAY 64 OF ADDRESS;
		stages*: ARRAY MaxStages OF Stage; count-: SIGNED32
	END;

(* Parse one foreground pipeline; each stage borrows storage. Strip
   matching quotes, including empty quoted words. Outside quotes, blanks
   delimit words. Never dispatch a partial or truncated line. *)
PROCEDURE Parse*(line: ADDRESS; VAR storage: Storage): BOOLEAN;
VAR at, out, count, start, first: SIGNED32; quote, ch, pending, peek: CHAR; files: R.Files;
	PROCEDURE Finish(): BOOLEAN;
	BEGIN
		IF start < 0 THEN RETURN TRUE END;
		IF pending = 0X THEN
			IF count = LEN(storage.words) THEN KernelIO.ErrorLine("kernelcli: too many words"); RETURN FALSE END;
			storage.words[count] := ADDRESS OF storage.text[start]; INC(count)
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
		IF (pipe OR (storage.count # 0)) & (Args.Matches(name,"exit") OR Args.Matches(name,"quit")) THEN
			KernelIO.ErrorLine("kernelcli: exit cannot be piped"); RETURN FALSE
		END;
		IF storage.count = LEN(storage.stages) THEN KernelIO.ErrorLine("kernelcli: too many pipeline stages"); RETURN FALSE END;
		storage.stages[storage.count].name := name;
		Args.WordRange(storage.words,first+1,count-first-1,storage.stages[storage.count].args);
		storage.stages[storage.count].files := files; INC(storage.count);
		first := count; files.input := 0; files.output := 0; files.append := FALSE; RETURN TRUE
	END EndStage;
BEGIN
	at := 0; out := 0; count := 0; quote := 0X; start := -1; pending := 0X;
	first := 0; storage.count := 0; files.input := 0; files.output := 0; files.append := FALSE;
	LOOP
		SYSTEM.GET(line+at, ch);
		IF ch = 0X THEN EXIT END;
		IF at >= LEN(storage.text)-1 THEN KernelIO.ErrorLine("kernelcli: command too long"); RETURN FALSE END;
		INC(at);
		IF (ch = 0AX) OR (ch = 0DX) THEN KernelIO.ErrorLine("kernelcli: expected a single line"); RETURN FALSE END;
		IF (quote = 0X) & ((ch = ' ') OR (ch = 09X) OR (ch = '<') OR (ch = '>') OR (ch = '|')) THEN
			IF ~Finish() THEN RETURN FALSE END;
			IF ch = '|' THEN IF ~EndStage(TRUE) THEN RETURN FALSE END
			ELSIF (ch = '<') OR (ch = '>') THEN
				IF count = first THEN KernelIO.ErrorLine("kernelcli: expected a command before redirection"); RETURN FALSE END;
				IF pending # 0X THEN KernelIO.ErrorLine("kernelcli: expected a redirection filename"); RETURN FALSE END;
				IF ((ch = '<') & (files.input # 0)) OR ((ch = '>') & (files.output # 0)) THEN
					KernelIO.ErrorLine("kernelcli: duplicate redirection"); RETURN FALSE
				END;
				pending := ch;
				IF ch = '>' THEN
					SYSTEM.GET(line+at,peek); IF peek = '>' THEN
						IF at >= LEN(storage.text)-1 THEN KernelIO.ErrorLine("kernelcli: command too long"); RETURN FALSE END;
						INC(at); files.append := TRUE
					END
				END
			END
		ELSE
			IF start < 0 THEN start := out END;
			IF (quote # 0X) & (ch = quote) THEN quote := 0X
			ELSIF (quote = 0X) & ((ch = 22X) OR (ch = 27X)) THEN quote := ch
			ELSIF (quote = 0X) & ((ch = '&') OR (ch = ';')) THEN
				KernelIO.ErrorLine("kernelcli: unsupported command operator"); RETURN FALSE
			ELSE storage.text[out] := ch; INC(out) END
		END
	END;
	IF quote # 0X THEN KernelIO.ErrorLine("kernelcli: unterminated quote"); RETURN FALSE END;
	IF ~Finish() THEN RETURN FALSE END;
	RETURN EndStage(FALSE)
END Parse;

END KernelCommandLine.
