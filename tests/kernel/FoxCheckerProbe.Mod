MODULE FoxCheckerProbe;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Diagnostics, Formats := FoxFormats, Global := FoxGlobal, Parser := FoxParser,
	Scan := FoxScanner, Semantics := FoxSemanticChecker, Symbols := FoxTextualSymbolFile,
	Tree := FoxSyntaxTree, IO := KernelIO, KernelLog, Sys := LinuxAMD64Syscalls,
	Options, Streams, Strings;

PROCEDURE Parse(CONST name,source: ARRAY OF CHAR; diag: Diagnostics.DiagnosticsList): Tree.Module;
VAR reader: Streams.StringReader; scanner: Scan.Scanner; parser: Parser.Parser;
BEGIN
	Streams.OpenStringReader(reader,source);
	scanner := Scan.NewScanner(name,reader,0,diag);
	parser := Parser.NewParser(scanner,diag,'UNIX,AMD64');
	RETURN parser.Module()
END Parse;

PROCEDURE Check(diag: Diagnostics.DiagnosticsList): SIGNED32;
VAR system: Global.System; format: Formats.SymbolFileFormat; options: Options.Options;
	checker: Semantics.Checker; cache: Tree.ModuleScope; module: Tree.Module;
	import: Tree.Import; symbol: Tree.Symbol; entries: Diagnostics.EntryArray;
BEGIN
	NEW(system,8,8,64,8,64,64,64,128,0,FALSE);
	Global.SetDefaultDeclarations(system,8); Global.SetDefaultOperators(system);
	system.SetCellsAreObjects(TRUE); system.SetPlatformCallingConvention(Tree.CCallingConvention);
	NEW(options); format := Symbols.Get(); format.DefineOptions(options); format.GetOptions(options);
	format.Initialize(diag,system,'obj/amd64/');
	module := Parse('Provider.Mod',
		'MODULE Provider IN TEST; CONST Answer* = 42; PROCEDURE Get*(): SIGNED64; BEGIN RETURN Answer END Get; END Provider.',diag);
	IF (module = NIL) OR (diag.nofErrors # 0) THEN RETURN 1 END;
	checker := Semantics.NewChecker(diag,FALSE,FALSE,system,format,cache,'AMD'); checker.Module(module);
	IF checker.error OR (diag.nofErrors # 0) OR ~format.Export(module,cache) THEN RETURN 2 END;

	(* Clear the cache so the aliased import has to read the published .Sym. *)
	cache := NIL;
	module := Parse('Consumer.Mod',
		'MODULE Consumer; IMPORT P := Provider IN TEST; CONST Value* = P.Answer + 1; VAR result: SIGNED64; BEGIN result := P.Get() END Consumer.',diag);
	IF (module = NIL) OR (diag.nofErrors # 0) THEN RETURN 3 END;
	checker := Semantics.NewChecker(diag,FALSE,FALSE,system,format,cache,'AMD'); checker.Module(module);
	IF checker.error OR (diag.nofErrors # 0) THEN RETURN 4 END;
	import := module.moduleScope.FindImport(Tree.NewIdentifier('P'));
	IF (import = NIL) OR (import.module = NIL) OR (import.module.sourceName # 'obj/amd64/TEST-Provider.Sym') THEN RETURN 5 END;
	symbol := module.moduleScope.FindSymbol(Tree.NewIdentifier('Value'));
	IF (symbol = NIL) OR ~(symbol IS Tree.Constant) OR ~(Tree.Resolved IN symbol.state) THEN RETURN 6 END;

	module := Parse('Invalid.Mod','MODULE Invalid; VAR n: SIGNED64; BEGIN n := TRUE END Invalid.',diag);
	IF (module = NIL) OR (diag.nofErrors # 0) THEN RETURN 7 END;
	checker := Semantics.NewChecker(diag,FALSE,FALSE,system,format,cache,'AMD'); checker.Module(module);
	IF ~checker.error OR (diag.nofErrors # 1) THEN RETURN 8 END;
	entries := diag.GetEntries();
	IF (entries[0].source # 'Invalid.Mod') OR (entries[0].position <= 0) OR
		(Strings.Pos('incompatible',entries[0].message) < 0) THEN RETURN 9 END;
	IF IO.WriteLine(1,'Fox checker OK') # 0 THEN RETURN 10 END;
	RETURN 0
END Check;

PROCEDURE Main;
VAR diag: Diagnostics.DiagnosticsList; out: Streams.Writer; result: SIGNED32;
BEGIN
	NEW(diag); result := Check(diag);
	IF result # 0 THEN
		Streams.OpenWriter(out,KernelLog.Send); diag.ToStream(out,Diagnostics.All); out.Update
	END;
	Sys.ExitThread(result)
END Main;

BEGIN Main END FoxCheckerProbe.
