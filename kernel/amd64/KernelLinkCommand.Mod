MODULE KernelLinkCommand;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, L := KernelLinker, Diagnostics, IO := KernelIO, Streams, Strings, KernelLog;

CONST Success = 'Link successful. Written files: ';

PROCEDURE Bad(CONST message: ARRAY OF CHAR): SIGNED32;
BEGIN IO.ErrorLine(message); RETURN 1 END Bad;

(* A2 accepts decimal and Oberon hexadecimal. Also accept Linux-style 0x.
   Keep the hosted displacement bound and reject malformed input, not a
   truncated prefix or an overflow that happens to become page-aligned. *)
PROCEDURE Displacement(word: ADDRESS; VAR value: SIGNED64): BOOLEAN;
VAR text: ARRAY 32 OF CHAR; n,i,radix,digit: SIGNED64; ch: CHAR;
BEGIN
	IF ~L.ReadWord(word,text) THEN RETURN FALSE END;
	n := Strings.Length(text); i := 0; radix := 10; value := 0;
	IF (n > 2) & (text[0] = '0') & (CAP(text[1]) = 'X') THEN radix := 16; i := 2
	ELSIF CAP(text[n-1]) = 'H' THEN radix := 16; DEC(n)
	END;
	IF i = n THEN RETURN FALSE END;
	WHILE i < n DO
		ch := CAP(text[i]);
		IF (ch >= '0') & (ch <= '9') THEN digit := ORD(ch)-ORD('0')
		ELSIF (ch >= 'A') & (ch <= 'F') THEN digit := ORD(ch)-ORD('A')+10
		ELSE RETURN FALSE END;
		IF (digit >= radix) OR (value > (MAX(SIGNED32)-digit) DIV radix) THEN RETURN FALSE END;
		value := value*radix+digit; INC(i)
	END;
	RETURN TRUE
END Displacement;

(* Accept the hosted option spellings for this backend, without silently
   accepting options whose semantics the kernel linker does not implement. *)
PROCEDURE Run*(CONST args: Args.List): SIGNED32;
VAR options: L.Options; modules: Args.List; word: ADDRESS;
	silent: BOOLEAN; result: SIGNED32; err: Streams.Writer; diagnostics: Diagnostics.StreamDiagnostics;
BEGIN
	L.Defaults(options); options.output := 'oberon'; options.executable := FALSE;
	modules := args; silent := FALSE;
	LOOP
		IF modules.count = 0 THEN EXIT END;
		word := Args.Item(modules,0);
		IF Args.Matches(word,'--') THEN Args.SkipFirst(modules); EXIT END;
		IF ~Args.MatchesPrefix(word,'-') THEN EXIT END;
		IF Args.Matches(word,'--executable') THEN options.executable := TRUE
		ELSIF Args.Matches(word,'--silent') THEN silent := TRUE
		ELSIF Args.Matches(word,'--useAll') OR Args.Matches(word,'-a') THEN options.useAll := TRUE
		ELSIF Args.Matches(word,'--strict') OR Args.Matches(word,'-s') THEN options.strict := TRUE
		ELSIF Args.Matches(word,'-as') OR Args.Matches(word,'-sa') THEN options.useAll := TRUE; options.strict := TRUE
		ELSIF Args.Matches(word,'-p=Linux64') OR Args.Matches(word,'--platform=Linux64') OR
			Args.Matches(word,'--fileFormat=ELF64') OR Args.Matches(word,'--extension=.Obj') THEN
			(* Already selected by the kernel backend. *)
		ELSIF Args.MatchesPrefix(word,'--path=') THEN
			options.searchInstalled := FALSE;
			IF ~L.ReadWord(word+7,options.directory) THEN RETURN Bad('Linker.Link: invalid object directory') END
		ELSIF Args.MatchesPrefix(word,'--fileName=') THEN
			IF ~L.ReadWord(word+11,options.output) THEN RETURN Bad('Linker.Link: invalid output filename') END
		ELSIF Args.MatchesPrefix(word,'--logFileName=') THEN
			IF ~L.ReadWord(word+14,options.logName) THEN RETURN Bad('Linker.Link: invalid link map filename') END
		ELSIF Args.MatchesPrefix(word,'--displacement=') THEN
			IF ~Displacement(word+15,options.base) THEN RETURN Bad('Linker.Link: invalid ELF64 displacement') END
		ELSIF Args.MatchesPrefix(word,'--linkRoot=') THEN
			IF ~L.ReadWord(word+11,options.linkRoot) THEN RETURN Bad('Linker.Link: invalid section prefix') END
		ELSE RETURN Bad('Linker.Link: unsupported option (expected Linux64 ELF64)')
		END;
		Args.SkipFirst(modules)
	END;
	IF modules.count = 0 THEN RETURN Bad('usage: Linker.Link -p=Linux64 --fileFormat=ELF64 --executable --fileName=OUTPUT MODULE ...') END;
	Streams.OpenWriter(err,KernelLog.Send); NEW(diagnostics,err);
	result := L.Link(options,modules,diagnostics); err.Update;
	IF (result = 0) & ~silent THEN
		IF IO.WriteAll(1,Success,Strings.Length(Success)) # 0 THEN RETURN 1 END;
		IF options.logName # '' THEN
			IF (IO.WriteAll(1,options.output,Strings.Length(options.output)) # 0) OR (IO.WriteAll(1,', ',2) # 0) OR
				(IO.WriteLine(1,options.logName) # 0) THEN RETURN 1 END
		ELSIF IO.WriteLine(1,options.output) # 0 THEN RETURN 1 END
	END;
	RETURN result
END Run;

END KernelLinkCommand.
