MODULE FoxScannerProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Basic := FoxBasic, Scan := FoxScanner, Commands, Diagnostics, Options, Streams, Sys := LinuxAMD64Syscalls;

PROCEDURE Check(): SIGNED32;
VAR s: Scan.Scanner; token: Scan.Token; reader: Streams.Reader; bad: Streams.StringReader;
	context: Commands.Context; options: Options.Options; diagnostics: Diagnostics.DiagnosticsList;
	platform: ARRAY 32 OF CHAR; comment,number,text: BOOLEAN;
BEGIN
	NEW(context,NIL,NIL,NIL,NIL,NIL);
	IF (context = NIL) OR (context.in = NIL) OR (context.arg = NIL) OR (context.out = NIL) OR (context.error = NIL) THEN RETURN 1 END;
	NEW(options); IF options = NIL THEN RETURN 2 END;
	options.Add('p','platform',Options.String); options.Add(0X,'check',Options.Flag);
	IF ~options.ParseString('-p=KernelAMD64 --check',context.error) OR
		~options.GetString('platform',platform) OR (platform # 'KernelAMD64') OR ~options.GetFlag('check') THEN RETURN 3 END;
	reader := Basic.GetFileReader('source input.Mod'); IF reader = NIL THEN RETURN 4 END;
	NEW(diagnostics); IF diagnostics = NIL THEN RETURN 5 END;
	s := Scan.NewScanner('source input.Mod',reader,0,diagnostics);
	IF (s = NIL) OR ~s.GetNextToken(token) OR (token.symbol # Scan.Module) THEN RETURN 6 END;
	IF ~s.GetNextToken(token) OR (token.symbol # Scan.Identifier) OR (token.identifierString # 'Example') THEN RETURN 7 END;
	comment := FALSE; number := FALSE; text := FALSE;
	LOOP
		IF ~s.GetNextToken(token) THEN RETURN 8 END;
		CASE token.symbol OF
			Scan.Comment: comment := TRUE
			| Scan.Number: number := (token.integer = 42) & (token.position.line = 2)
			| Scan.String: text := (token.string^ = 'hello')
		ELSE
		END;
		IF token.symbol = Scan.EndOfText THEN EXIT END
	END;
	IF ~comment OR ~number OR ~text OR (diagnostics.nofErrors # 0) THEN RETURN 9 END;
	Streams.OpenStringReader(bad,'(* unfinished');
	s := Scan.NewScanner('broken.Mod',bad,0,diagnostics);
	IF (s = NIL) OR s.GetNextToken(token) OR (diagnostics.nofErrors # 1) THEN RETURN 10 END;
	context.out.String('Fox scanner OK'); context.out.Ln; context.out.Update;
	IF context.out.res # Streams.Ok THEN RETURN 11 END;
	RETURN 0
END Check;

BEGIN Sys.ExitThread(Check()) END FoxScannerProbe.
