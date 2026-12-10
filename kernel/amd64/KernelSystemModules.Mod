MODULE KernelSystemModules;
(* SPDX-License-Identifier: GPL-3.0-only *)
(* Retained-session subset of the A2 System.Mod module commands (TF). *)

#IF KERNEL_WIDE_SHELL THEN
IMPORT Args := KernelArguments, Commands, KernelContextCall, Loader := KernelSymbolCheck,
	Names := KernelCommandNames, Options, Streams;

TYPE Listing = OBJECT
	VAR out: Streams.Writer; module: Names.Identifier; lines: BOOLEAN;

	PROCEDURE Module(CONST name: ARRAY OF CHAR): BOOLEAN;
	BEGIN
		IF lines THEN out.Ln ELSE out.Char(' ') END;
		out.String(name); RETURN out.res = Streams.Ok
	END Module;

	PROCEDURE Command(CONST name: ARRAY OF CHAR): BOOLEAN;
	BEGIN
		out.String(module); out.Char('.'); out.String(name); out.Ln;
		RETURN out.res = Streams.Ok
	END Command;
END Listing;

PROCEDURE ListModules*(CONST modules: Loader.Session; CONST args: Args.List): SIGNED64;
VAR context: Commands.Context; options: Options.Options; list: Listing;
BEGIN
	context := KernelContextCall.Open(args); IF context = NIL THEN RETURN 1 END;
	NEW(options); NEW(list); IF (options = NIL) OR (list = NIL) THEN RETURN 1 END;
	options.Add('l','ln',Options.Flag); options.Add('r','reverse',Options.Flag);
	IF options.Parse(context.arg,context.error) THEN
		list.out := context.out; list.lines := options.GetFlag('ln');
		IF ~Loader.VisitModules(modules,options.GetFlag('reverse'),list.Module) THEN context.result := Commands.CommandError END
	ELSE context.result := Commands.CommandParseError
	END;
	RETURN KernelContextCall.Finish(context)
END ListModules;

PROCEDURE Name(context: Commands.Context; CONST args: Args.List; VAR module: Names.Identifier): BOOLEAN;
BEGIN
	IF (args.count = 1) & context.arg.GetString(module) & (module[0] # 0X) THEN RETURN TRUE END;
	context.error.String('Expected one module name'); context.error.Ln;
	context.result := Commands.CommandParseError; RETURN FALSE
END Name;

PROCEDURE Load*(VAR modules: Loader.Session; CONST args: Args.List): SIGNED64;
VAR context: Commands.Context; target: Names.Target; result: SIGNED64; already: BOOLEAN;
BEGIN
	context := KernelContextCall.Open(args); IF context = NIL THEN RETURN 1 END;
	IF (args.count # 1) OR ~Names.Parse(Args.Item(args,0),target) OR (target.proc[0] # 0X) THEN
		context.error.String('Expected one module name'); context.error.Ln;
		context.result := Commands.CommandParseError
	ELSE
		result := Loader.LoadSession(modules,target,already);
		IF result = 0 THEN
			context.out.String(target.module);
			IF already THEN context.out.String(' is already loaded.') ELSE context.out.String(' loaded.') END;
			context.out.Ln
		ELSE
			context.error.String('Could not load module '); context.error.String(target.module); context.error.Ln;
			context.result := Commands.CommandError
		END
	END;
	RETURN KernelContextCall.Finish(context)
END Load;

PROCEDURE IsLoaded*(CONST modules: Loader.Session; CONST args: Args.List): SIGNED64;
VAR context: Commands.Context; module: Names.Identifier;
BEGIN
	context := KernelContextCall.Open(args); IF context = NIL THEN RETURN 1 END;
	IF Name(context,args,module) THEN
		context.out.String('Module '); context.out.String(module);
		IF Loader.IsLoaded(modules,module) THEN context.out.String(' is loaded.')
		ELSE context.out.String(' is not loaded.') END;
		context.out.Ln
	END;
	RETURN KernelContextCall.Finish(context)
END IsLoaded;

PROCEDURE ListCommands*(CONST modules: Loader.Session; CONST args: Args.List): SIGNED64;
VAR context: Commands.Context; list: Listing;
BEGIN
	context := KernelContextCall.Open(args); IF context = NIL THEN RETURN 1 END;
	NEW(list); IF list = NIL THEN RETURN 1 END;
	IF Name(context,args,list.module) THEN
		list.out := context.out;
		IF ~Loader.IsLoaded(modules,list.module) THEN
			context.error.String('Module not found'); context.error.Ln; context.result := Commands.CommandError
		ELSIF ~Loader.VisitCommands(modules,list.module,list.Command) THEN context.result := Commands.CommandError
		END
	END;
	RETURN KernelContextCall.Finish(context)
END ListCommands;
#END

END KernelSystemModules.
