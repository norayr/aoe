MODULE KernelLinkCommand;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, L := KernelLinker, Diagnostics, IO := KernelIO, Streams, Strings, KernelLog;

CONST Success = 'Link successful. Written files: ';

PROCEDURE Bad(CONST message: ARRAY OF CHAR): SIGNED32;
BEGIN IO.ErrorLine(message); RETURN 1 END Bad;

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
		ELSIF Args.Matches(word,'-p=Linux64') OR Args.Matches(word,'--platform=Linux64') OR
			Args.Matches(word,'--fileFormat=ELF64') OR Args.Matches(word,'--extension=.Obj') THEN
			(* Already selected by the kernel backend. *)
		ELSIF Args.MatchesPrefix(word,'--path=') THEN
			options.searchInstalled := FALSE;
			IF ~L.ReadWord(word+7,options.directory) THEN RETURN Bad('Linker.Link: invalid object directory') END
		ELSIF Args.MatchesPrefix(word,'--fileName=') THEN
			IF ~L.ReadWord(word+11,options.output) THEN RETURN Bad('Linker.Link: invalid output filename') END
		ELSE RETURN Bad('Linker.Link: unsupported option (expected Linux64 ELF64)')
		END;
		Args.SkipFirst(modules)
	END;
	IF modules.count = 0 THEN RETURN Bad('usage: Linker.Link -p=Linux64 --fileFormat=ELF64 --executable --fileName=OUTPUT MODULE ...') END;
	Streams.OpenWriter(err,KernelLog.Send); NEW(diagnostics,err);
	result := L.Link(options,modules,diagnostics); err.Update;
	IF (result = 0) & ~silent THEN
		IF IO.WriteAll(1,Success,Strings.Length(Success)) # 0 THEN RETURN 1 END;
		IF IO.WriteLine(1,options.output) # 0 THEN RETURN 1 END
	END;
	RETURN result
END Run;

END KernelLinkCommand.
