MODULE FoxParserProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Basic := FoxBasic, Clock, Dates, DeepTypes, Diagnostics, Parser := FoxParser, Scan := FoxScanner,
	Tree := FoxSyntaxTree, Streams, IO := KernelIO, Sys := LinuxAMD64Syscalls;

PROCEDURE CheckClock(): BOOLEAN;
VAR time,date: SIGNED32;
BEGIN
	RETURN Clock.FromUnix(-1,time,date) & (time = 23*4096+59*64+59) & (date = 69*512+12*32+31) &
		Clock.FromUnix(951782400,time,date) & (time = 0) & (date = 100*512+2*32+29) &
		Clock.FromUnix(4107542400,time,date) & (time = 0) & (date = 200*512+3*32+1) &
		~Clock.FromUnix(253402300800,time,date) & Dates.ValidDateTime(Dates.Now())
END CheckClock;

PROCEDURE Check(): SIGNED32;
VAR diag: Diagnostics.DiagnosticsList; reader: Streams.Reader; bad: Streams.StringReader;
	scanner: Scan.Scanner; parser: Parser.Parser; module: Tree.Module; import: Tree.Import; object: DeepTypes.Base;
	procedure: Tree.Procedure; constant: Tree.Constant;
BEGIN
	IF ~CheckClock() THEN RETURN 1 END;
	object := DeepTypes.Make();
	IF (object = NIL) OR ~(object IS DeepTypes.Fourth) OR ~(object IS DeepTypes.Leaf) OR
		(object IS DeepTypes.Sibling) OR (object.Value() # 42) THEN RETURN 2 END;
	WITH object: DeepTypes.Leaf DO IF object.Value() # 42 THEN RETURN 3 END
	ELSE RETURN 3
	END;
	NEW(diag); reader := Basic.GetFileReader('source input.Mod');
	IF (reader = NIL) OR (diag = NIL) THEN RETURN 4 END;
	scanner := Scan.NewScanner('source input.Mod',reader,0,diag);
	parser := Parser.NewParser(scanner,diag,'UNIX,AMD64'); module := parser.Module();
	IF (module = NIL) OR (diag.nofErrors # 0) OR (module.name # Tree.NewIdentifier('Example')) OR
		(module.context # Tree.NewIdentifier('TEST')) THEN RETURN 5 END;
	import := module.moduleScope.GetImport(1);
	IF (import = NIL) OR (import.name # Tree.NewIdentifier('A')) OR
		(import.moduleName # Tree.NewIdentifier('Alias')) OR (import.context # Tree.NewIdentifier('TEST')) THEN RETURN 6 END;
	IF module.moduleScope.procedures = NIL THEN RETURN 7 END;
	procedure := module.moduleScope.procedures.GetProcedure(0); constant := module.moduleScope.firstConstant;
	IF (module.moduleScope.bodyProcedure = NIL) OR (procedure = NIL) OR (procedure.name # Tree.NewIdentifier('Get')) OR
		(constant = NIL) OR (constant.name # Tree.NewIdentifier('Choice')) OR (constant.nextConstant # NIL) THEN RETURN 7 END;
	Streams.OpenStringReader(bad,'MODULE Broken; END Other.');
	scanner := Scan.NewScanner('broken.Mod',bad,0,diag);
	parser := Parser.NewParser(scanner,diag,''); module := parser.Module();
	IF diag.nofErrors = 0 THEN RETURN 8 END;
	IF IO.WriteLine(1,'Fox parser OK') # 0 THEN RETURN 9 END;
	RETURN 0
END Check;

BEGIN Sys.ExitThread(Check()) END FoxParserProbe.
