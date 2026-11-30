MODULE KernelCommandLine;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, R := KernelRedirection, KernelIO;

TYPE Storage* = RECORD
	text: ARRAY 4096 OF CHAR;
	words: ARRAY 64 OF ADDRESS; files*: R.Files
END;

(* Parse exactly one command; the returned view borrows storage. Strip
   matching quotes, including empty quoted words. Outside quotes, blanks
   delimit words. Never dispatch a partial or truncated line. *)
PROCEDURE Parse*(line: ADDRESS; VAR storage: Storage; VAR args: Args.List): BOOLEAN;
VAR at, out, count, start: SIGNED32; quote, ch, pending, peek: CHAR;
	PROCEDURE Finish(): BOOLEAN;
	BEGIN
		IF start < 0 THEN RETURN TRUE END;
		IF pending = 0X THEN
			IF count = LEN(storage.words) THEN KernelIO.ErrorLine("kernelcli: too many words"); RETURN FALSE END;
			storage.words[count] := ADDRESS OF storage.text[start]; INC(count)
		ELSIF start = out THEN KernelIO.ErrorLine("kernelcli: empty redirection filename"); RETURN FALSE
		ELSIF pending = '<' THEN storage.files.input := ADDRESS OF storage.text[start]
		ELSE storage.files.output := ADDRESS OF storage.text[start] END;
		storage.text[out] := 0X; INC(out); start := -1; pending := 0X; RETURN TRUE
	END Finish;
BEGIN
	at := 0; out := 0; count := 0; quote := 0X; start := -1; pending := 0X;
	storage.files.input := 0; storage.files.output := 0; storage.files.append := FALSE;
	LOOP
		SYSTEM.GET(line+at, ch);
		IF ch = 0X THEN EXIT END;
		IF at >= LEN(storage.text)-1 THEN KernelIO.ErrorLine("kernelcli: command too long"); RETURN FALSE END;
		INC(at);
		IF (ch = 0AX) OR (ch = 0DX) THEN KernelIO.ErrorLine("kernelcli: expected a single line"); RETURN FALSE END;
		IF (quote = 0X) & ((ch = ' ') OR (ch = 09X) OR (ch = '<') OR (ch = '>')) THEN
			IF ~Finish() THEN RETURN FALSE END;
			IF (ch = '<') OR (ch = '>') THEN
				IF count = 0 THEN KernelIO.ErrorLine("kernelcli: expected a command before redirection"); RETURN FALSE END;
				IF pending # 0X THEN KernelIO.ErrorLine("kernelcli: expected a redirection filename"); RETURN FALSE END;
				IF ((ch = '<') & (storage.files.input # 0)) OR ((ch = '>') & (storage.files.output # 0)) THEN
					KernelIO.ErrorLine("kernelcli: duplicate redirection"); RETURN FALSE
				END;
				pending := ch;
				IF ch = '>' THEN
					SYSTEM.GET(line+at,peek); IF peek = '>' THEN
						IF at >= LEN(storage.text)-1 THEN KernelIO.ErrorLine("kernelcli: command too long"); RETURN FALSE END;
						INC(at); storage.files.append := TRUE
					END
				END
			END
		ELSE
			IF start < 0 THEN start := out END;
			IF (quote # 0X) & (ch = quote) THEN quote := 0X
			ELSIF (quote = 0X) & ((ch = 22X) OR (ch = 27X)) THEN quote := ch
			ELSIF (quote = 0X) & ((ch = '|') OR (ch = '&') OR (ch = ';')) THEN
				KernelIO.ErrorLine("kernelcli: unsupported command operator"); RETURN FALSE
			ELSE storage.text[out] := ch; INC(out) END
		END
	END;
	IF quote # 0X THEN KernelIO.ErrorLine("kernelcli: unterminated quote"); RETURN FALSE END;
	IF ~Finish() THEN RETURN FALSE END;
	IF pending # 0X THEN KernelIO.ErrorLine("kernelcli: expected a redirection filename"); RETURN FALSE END;
	IF count = 0 THEN KernelIO.ErrorLine("kernelcli: empty command"); RETURN FALSE END;
	Args.FromWords(storage.words, count, args); RETURN TRUE
END Parse;

END KernelCommandLine.
