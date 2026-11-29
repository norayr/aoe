MODULE KernelCommandLine;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, KernelIO;

TYPE Storage* = RECORD
	text: ARRAY 4096 OF CHAR;
	words: ARRAY 64 OF ADDRESS
END;

(* Parse exactly one command; the returned view borrows storage. Strip
   matching quotes, including empty quoted words. Outside quotes, blanks
   delimit words. Never dispatch a partial or truncated line. *)
PROCEDURE Parse*(line: ADDRESS; VAR storage: Storage; VAR args: Args.List): BOOLEAN;
VAR at, out, count: SIGNED32; quote, ch: CHAR; inWord: BOOLEAN;
BEGIN
	at := 0; out := 0; count := 0; quote := 0X; inWord := FALSE;
	LOOP
		SYSTEM.GET(line+at, ch);
		IF ch = 0X THEN EXIT END;
		IF at = LEN(storage.text)-1 THEN KernelIO.ErrorLine("kernelcli: command too long"); RETURN FALSE END;
		INC(at);
		IF (ch = 0AX) OR (ch = 0DX) THEN KernelIO.ErrorLine("kernelcli: expected a single line"); RETURN FALSE END;
		IF (quote = 0X) & ((ch = ' ') OR (ch = 09X)) THEN
			IF inWord THEN storage.text[out] := 0X; INC(out); inWord := FALSE END
		ELSE
			IF ~inWord THEN
				IF count = LEN(storage.words) THEN KernelIO.ErrorLine("kernelcli: too many words"); RETURN FALSE END;
				storage.words[count] := ADDRESS OF storage.text[out]; INC(count); inWord := TRUE
			END;
			IF (quote # 0X) & (ch = quote) THEN quote := 0X
			ELSIF (quote = 0X) & ((ch = 22X) OR (ch = 27X)) THEN quote := ch
			ELSIF (quote = 0X) & ((ch = '|') OR (ch = '<') OR (ch = '>') OR (ch = '&') OR (ch = ';')) THEN
				KernelIO.ErrorLine("kernelcli: unsupported command operator"); RETURN FALSE
			ELSE storage.text[out] := ch; INC(out) END
		END
	END;
	IF quote # 0X THEN KernelIO.ErrorLine("kernelcli: unterminated quote"); RETURN FALSE END;
	IF count = 0 THEN KernelIO.ErrorLine("kernelcli: empty command"); RETURN FALSE END;
	storage.text[out] := 0X; Args.FromWords(storage.words, count, args); RETURN TRUE
END Parse;

END KernelCommandLine.
