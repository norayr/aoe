MODULE KernelShellSession;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Cmd := KernelCommandLine, Aliases := KernelAliases, Files := KernelShellFiles,
	Pipeline := KernelPipeline, Jobs := KernelJobs, Redir := KernelRedirection, IO := KernelIO, Sys := LinuxAMD64Syscalls,
	Loader := KernelSymbolCheck
	#IF KERNEL_WIDE_SHELL THEN
	, Legacy := KernelLegacyRecipes, B := KernelBuiltinNames, Names := KernelCommandNames, SystemModules := KernelSystemModules
	#END
	;

CONST MaxDepth = 16;
TYPE Session* = RECORD
	aliases-: Aliases.Table; jobs*: Jobs.Session; depth: SIGNED32; aliasPath: ARRAY 4096 OF CHAR; prompt: Prompt;
	modules: Loader.Session;
	#IF KERNEL_WIDE_SHELL THEN
	retain: BOOLEAN;
	#END
END;
	Prompt* = PROCEDURE(VAR s: Session; dispatch: Pipeline.Dispatch): SIGNED64;

PROCEDURE Remember(VAR s: Session; path: ADDRESS): BOOLEAN;
VAR i: SIGNED32; ch: CHAR;
BEGIN
	FOR i := 0 TO LEN(s.aliasPath)-1 DO
		SYSTEM.GET(path+i,ch); s.aliasPath[i] := ch; IF ch = 0X THEN RETURN TRUE END
	END;
	RETURN FALSE
END Remember;

PROCEDURE Table(VAR s: Session): BOOLEAN;
BEGIN IF s.aliases = NIL THEN NEW(s.aliases) END; RETURN s.aliases # NIL END Table;

PROCEDURE SkipSpace(VAR path: ADDRESS): CHAR;
VAR ch: CHAR;
BEGIN SYSTEM.GET(path,ch); WHILE (ch = ' ') OR (ch = 09X) DO INC(path); SYSTEM.GET(path,ch) END; RETURN ch END SkipSpace;

PROCEDURE Load(VAR s: Session; path: ADDRESS; optional: BOOLEAN): SIGNED64;
VAR reader: Files.Reader; line: ARRAY 4096 OF CHAR; state: SIGNED32; result,fd: SIGNED64; text: ADDRESS; ch: CHAR;
BEGIN
	fd := Files.Open(reader,path);
	IF optional & (fd = -2) THEN RETURN 0 END;
	IF fd < 0 THEN IO.ErrorLine("kernelcli: cannot open alias file"); RETURN 1 END;
	result := 0;
	LOOP
		state := Files.Line(reader,line);
		IF state <= 0 THEN
			IF state < 0 THEN IO.ErrorLine("kernelcli: cannot read alias file"); result := 1 END; EXIT
		END;
		text := ADDRESS OF line[0]; ch := SkipSpace(text);
		IF (ch # '#') & (ch # 0X) THEN
			IF ~Table(s) THEN result := 1; EXIT END;
			IF Args.MatchesPrefix(text,"alias") THEN
				SYSTEM.GET(text+5,ch); IF (ch = ' ') OR (ch = 09X) THEN INC(text,6) END
			END;
			IF SkipSpace(text) # 0X THEN result := s.aliases.Define(text); IF result # 0 THEN EXIT END END
		END
	END;
	IF ~Files.Close(reader) & (result = 0) THEN result := 1 END;
	IF (result = 0) & ~Remember(s,path) THEN RETURN 1 END;
	RETURN result
END Load;

PROCEDURE Init*(VAR s: Session; prompt: Prompt): SIGNED64;
VAR ok: BOOLEAN;
	PROCEDURE Default(CONST path: ARRAY OF CHAR): BOOLEAN;
	BEGIN RETURN Remember(s,ADDRESS OF path[0]) END Default;
BEGIN
	s.aliases := NIL; s.depth := 0; s.prompt := prompt; Jobs.Init(s.jobs); ok := Default("Shell.Alias");
	#IF KERNEL_WIDE_SHELL THEN
	s.retain := FALSE;
	#END
	RETURN Load(s,ADDRESS OF s.aliasPath[0],TRUE)
END Init;

#IF KERNEL_WIDE_SHELL THEN
PROCEDURE EnableRetention*(VAR s: Session);
BEGIN s.retain := TRUE END EnableRetention;

(* Called only for a single foreground stage in the original shell. Keep
   built-ins, listings and the explicit object tools on ordinary dispatch. *)
PROCEDURE Retained(VAR s: Session; CONST stage: Cmd.Stage; VAR status: SIGNED64): BOOLEAN;
VAR target: Names.Target; saved: Redir.Saved; load: BOOLEAN;
BEGIN
	load := Args.Matches(stage.name,B.LoadModule);
	IF load THEN
		IF ~s.retain THEN status := 1; IO.ErrorLine("System.Load: start aoe with --retain-modules"); RETURN TRUE END
	ELSIF ~s.retain OR ~Names.Parse(stage.name,target) OR (target.proc[0] = 0X) OR
		B.Contains(ADDRESS OF target.module[0],stage.name) THEN RETURN FALSE
	END;
	status := 1;
	IF Redir.Begin(stage.files,saved) THEN
		IF load THEN status := SystemModules.Load(s.modules,stage.args)
		ELSE status := Loader.DispatchSession(s.modules,target,stage.args) END;
		IF ~Redir.Restore(saved) THEN IO.ErrorLine("kernelcli: cannot restore shell descriptors"); status := 1 END
	END;
	RETURN TRUE
END Retained;
#END

PROCEDURE AliasFile(VAR s: Session; CONST args: Args.List; load: BOOLEAN): SIGNED64;
VAR path: ADDRESS; fd, closed: SIGNED64; ok: BOOLEAN; i: SIGNED32; ch: CHAR;
BEGIN
	path := Args.Item(args,0); IF path = 0 THEN path := ADDRESS OF s.aliasPath[0] END;
	IF (args.count > 1) OR Args.Matches(path,"") THEN IO.ErrorLine("kernelcli: expected at most one alias filename"); RETURN 2 END;
	i := 0; SYSTEM.GET(path,ch);
	WHILE ch # 0X DO
		INC(i); IF i = LEN(s.aliasPath) THEN IO.ErrorLine("kernelcli: alias filename too long"); RETURN 2 END;
		SYSTEM.GET(path+i,ch)
	END;
	IF load THEN RETURN Load(s,path,FALSE) END;
	REPEAT fd := Sys.Call6(257,-100,path,241H,1B6H,0,0) UNTIL fd # -4;
	IF fd < 0 THEN IO.ErrorLine("kernelcli: cannot create alias file"); RETURN 1 END;
	ok := (s.aliases = NIL) OR s.aliases.Write(SIGNED32(fd)); closed := Sys.Call3(3,fd,0,0);
	IF ~ok OR (closed # 0) THEN IO.ErrorLine("kernelcli: cannot write alias file"); RETURN 1 END;
	IF ~Remember(s,path) THEN RETURN 1 END;
	RETURN 0
END AliasFile;

(* Scripts have their own descriptors and never consume the command's stdin.
   A buffer may read ahead because it belongs to this script frame alone. *)
PROCEDURE Source*(VAR s: Session; dispatch: Pipeline.Dispatch; path: ADDRESS): SIGNED64;
VAR reader: Files.Reader; result: SIGNED64; line: ARRAY 4096 OF CHAR; state: SIGNED32; quit: BOOLEAN;
BEGIN
	IF s.depth = MaxDepth THEN IO.ErrorLine("kernelcli: script nesting limit exceeded"); RETURN 2 END;
	IF Files.Open(reader,path) < 0 THEN IO.ErrorLine("kernelcli: cannot open script"); RETURN 1 END;
	INC(s.depth); result := 0;
	LOOP
		state := Files.Line(reader,line);
		IF state <= 0 THEN
			IF state = -1 THEN IO.ErrorLine("kernelcli: cannot read script"); result := 1
			ELSIF state = -2 THEN IO.ErrorLine("kernelcli: invalid or overlong script line"); result := 2 END;
			EXIT
		END;
		result := Execute(s,dispatch,ADDRESS OF line[0],FALSE,quit);
		IF (result # 0) OR quit THEN EXIT END
	END;
	DEC(s.depth); IF ~Files.Close(reader) & (result = 0) THEN RETURN 1 END;
	RETURN result
END Source;

PROCEDURE SourceCommand*(VAR s: Session; dispatch: Pipeline.Dispatch; CONST args: Args.List): SIGNED64;
VAR path: ADDRESS;
BEGIN
	path := Args.Item(args,0);
	IF (args.count # 1) OR Args.Matches(path,"") THEN IO.ErrorLine("kernelcli: expected one script filename"); RETURN 2 END;
	RETURN Source(s,dispatch,path)
END SourceCommand;

PROCEDURE Nested(VAR s: Session; dispatch: Pipeline.Dispatch; CONST stage: Cmd.Stage): SIGNED64;
VAR saved: Redir.Saved; result: SIGNED64; runFile: BOOLEAN;
BEGIN
	IF s.depth = MaxDepth THEN IO.ErrorLine("kernelcli: shell nesting limit exceeded"); RETURN 2 END;
	runFile := Cmd.IsRunFile(stage.name);
	IF runFile THEN
		IF (stage.args.count # 1) OR Args.Matches(Args.Item(stage.args,0),"") THEN
			IO.ErrorLine("kernelcli: expected one script filename"); RETURN 2
		END
	ELSIF stage.args.count # 0 THEN IO.ErrorLine("kernelcli: batch takes no operands"); RETURN 2 END;
	IF ~Redir.Begin(stage.files,saved) THEN RETURN 1 END;
	INC(s.depth); result := 0;
	IF runFile THEN result := SourceCommand(s,dispatch,stage.args) END;
	IF result = 0 THEN result := s.prompt(s,dispatch) END;
	DEC(s.depth);
	IF ~Redir.Restore(saved) THEN IO.ErrorLine("kernelcli: cannot restore shell descriptors"); RETURN 1 END;
	RETURN result
END Nested;

#IF KERNEL_WIDE_SHELL THEN
PROCEDURE LegacyCommand(VAR s: Session; dispatch: Pipeline.Dispatch; CONST stage: Cmd.Stage): SIGNED64;
VAR recipe: Legacy.Reader; plan: Cmd.Storage; saved: Redir.Saved; line: ARRAY 4096 OF CHAR;
	result: SIGNED64; state,i,n: SIGNED32; path: ADDRESS; sep: CHAR; show,opened: BOOLEAN;
BEGIN
	IF s.depth = MaxDepth THEN IO.ErrorLine("kernelcli: recipe nesting limit exceeded"); RETURN 2 END;
	IF ~Redir.Begin(stage.files,saved) THEN RETURN 1 END;
	INC(s.depth); result := 0;
	IF Args.Matches(stage.name,B.DoFile) THEN
		path := Args.Item(stage.args,0);
		IF (stage.args.count # 1) OR Args.Matches(path,"") THEN
			IO.ErrorLine("System.DoFile: expected one filename"); result := 2
		ELSIF ~Legacy.Open(recipe,path) THEN IO.ErrorLine("System.DoFile: cannot open recipe"); result := 1
		END;
		opened := result = 0
	ELSE Legacy.Arguments(recipe,stage.args); opened := TRUE
	END;
	LOOP
		IF result # 0 THEN EXIT END;
		state := Legacy.Next(recipe,line);
		IF state <= 0 THEN
			IF state = -1 THEN IO.ErrorLine("kernelcli: cannot read recipe"); result := 1
			ELSIF state = -2 THEN IO.ErrorLine("kernelcli: malformed or overlong recipe command"); result := 2 END;
			EXIT
		END;
		(* System.Show consumes the exact argument tail rather than words.
		   Even unmatched quotes and shell punctuation are literal here. *)
		i := 0; WHILE (line[i] > ' ') & (line[i] # ';') DO INC(i) END;
		sep := line[i]; line[i] := 0X; show := Args.Matches(ADDRESS OF line[0],B.Show); line[i] := sep;
		IF show THEN
			IF sep # 0X THEN INC(i) END;
			n := i; WHILE line[n] # 0X DO INC(n) END;
			IF IO.WriteRange(1,line,i,n-i) # 0 THEN result := 1 END
		ELSIF ~Cmd.ParseLegacy(ADDRESS OF line[0],plan) THEN result := 2
		ELSIF Cmd.IsLegacy(plan.stages[0].name) THEN result := LegacyCommand(s,dispatch,plan.stages[0])
		ELSIF ~Retained(s,plan.stages[0],result) THEN result := Pipeline.Invoke(dispatch,plan.stages[0],s.modules)
		END
	END;
	IF opened & ~Legacy.Close(recipe) & (result = 0) THEN result := 1 END;
	DEC(s.depth);
	IF ~Redir.Restore(saved) THEN IO.ErrorLine("kernelcli: cannot restore recipe descriptors"); RETURN 1 END;
	RETURN result
END LegacyCommand;
#END

PROCEDURE Control(VAR s: Session; dispatch: Pipeline.Dispatch; CONST stage: Cmd.Stage; tail: ADDRESS; VAR quit: BOOLEAN): SIGNED64;
VAR name,part: ADDRESS; i,j: SIGNED64; n: SIGNED32; text: ARRAY 4096 OF CHAR; ch: CHAR;
BEGIN
	name := stage.name;
	#IF KERNEL_WIDE_SHELL THEN
	IF Cmd.IsLegacy(name) THEN RETURN LegacyCommand(s,dispatch,stage) END;
	#END
	IF Cmd.IsWait(name) THEN RETURN Jobs.WaitCommand(s.jobs,stage) END;
	IF Cmd.IsBatch(name) OR Cmd.IsRunFile(name) THEN RETURN Nested(s,dispatch,stage) END;
	IF (stage.files.input # 0) OR (stage.files.output # 0) THEN
		IO.ErrorLine("kernelcli: session commands do not take redirections"); RETURN 2
	END;
	IF Cmd.IsExit(name) THEN
		IF Jobs.Plain(stage) THEN quit := TRUE; RETURN 0 END;
		IO.ErrorLine("kernelcli: exit takes no operands"); RETURN 2
	ELSIF Cmd.IsSource(name) THEN RETURN SourceCommand(s,dispatch,stage.args)
	ELSIF Cmd.IsLoad(name) OR Cmd.IsSave(name) THEN RETURN AliasFile(s,stage.args,Cmd.IsLoad(name))
	ELSIF Cmd.IsAlias(name) THEN
		IF ~Table(s) THEN RETURN 1 END;
		IF tail = 0 THEN (* Direct argv may supply the definition as one word. *)
			n := 0;
			FOR i := 0 TO stage.args.count-1 DO
				IF i > 0 THEN IF n = LEN(text)-1 THEN RETURN 2 END; text[n] := ' '; INC(n) END;
				part := Args.Item(stage.args,i); j := 0; SYSTEM.GET(part,ch);
				WHILE ch # 0X DO
					IF n = LEN(text)-1 THEN RETURN 2 END;
					text[n] := ch; INC(n); INC(j); SYSTEM.GET(part+j,ch)
				END
			END;
			text[n] := 0X; tail := ADDRESS OF text[0]
		END;
		RETURN s.aliases.Define(tail)
	END;
	IF stage.args.count = 0 THEN IO.ErrorLine("kernelcli: expected an alias name"); RETURN 2 END;
	IF s.aliases # NIL THEN FOR i := 0 TO stage.args.count-1 DO s.aliases.Remove(Args.Item(stage.args,i)) END END;
	RETURN 0
END Control;

PROCEDURE Invoke*(VAR s: Session; dispatch: Pipeline.Dispatch; name: ADDRESS; CONST args: Args.List): SIGNED64;
VAR stage: Cmd.Stage; words: Aliases.Words; quit: BOOLEAN;
	#IF KERNEL_WIDE_SHELL THEN
	status: SIGNED64;
	#END
BEGIN
	stage.name := name; stage.args := args; Args.WordRange(words.raw,0,0,stage.spelling); stage.fromArgv := TRUE;
	stage.files.input := 0; stage.files.output := 0; stage.files.append := FALSE;
	IF Cmd.Stateful(name) THEN RETURN Control(s,dispatch,stage,0,quit) END;
	IF (s.aliases # NIL) & ~s.aliases.ExpandOne(stage,words) THEN RETURN 2 END;
	IF Cmd.IsLegacy(stage.name) THEN RETURN Control(s,dispatch,stage,0,quit) END;
	#IF KERNEL_WIDE_SHELL THEN
	IF Retained(s,stage,status) THEN RETURN status END;
	#END
	RETURN Pipeline.Invoke(dispatch,stage,s.modules)
END Invoke;

PROCEDURE Execute*(VAR s: Session; dispatch: Pipeline.Dispatch; line: ADDRESS; direct: BOOLEAN; VAR quit: BOOLEAN): SIGNED64;
VAR plan: Cmd.Storage; words: Aliases.Words; name, start: ADDRESS; ch: CHAR; i: SIGNED32;
	#IF KERNEL_WIDE_SHELL THEN
	status: SIGNED64;
	#END
BEGIN
	quit := FALSE;
	start := line; SYSTEM.GET(line,ch); WHILE (ch = ' ') OR (ch = 09X) DO INC(line); SYSTEM.GET(line,ch) END;
	IF ch = '#' THEN RETURN 0 END;
	IF ch = 0X THEN
		IF direct THEN IO.ErrorLine("kernelcli: expected a command"); RETURN 2 ELSE RETURN 0 END
	END;
	IF ~Cmd.Parse(start,plan) THEN RETURN 2 END;
	name := plan.stages[0].name;
	IF Cmd.Stateful(name) THEN
		WHILE (ch # 0X) & (ch # ' ') & (ch # 09X) DO INC(line); SYSTEM.GET(line,ch) END;
		RETURN Control(s,dispatch,plan.stages[0],line,quit)
	END;
	IF (s.aliases # NIL) & ~s.aliases.Expand(plan,words) THEN RETURN 2 END;
	FOR i := 0 TO plan.count-1 DO
		#IF KERNEL_WIDE_SHELL THEN
		IF Args.Matches(plan.stages[i].name,B.LoadModule) & (plan.background OR (plan.count # 1)) THEN
			IO.ErrorLine("System.Load: cannot pipe or background a module load"); RETURN 2
		END;
		#END
		IF Cmd.IsLegacy(plan.stages[i].name) THEN
			IF plan.background OR (plan.count # 1) THEN
				IO.ErrorLine("kernelcli: session commands cannot be piped or backgrounded"); RETURN 2
			END;
			RETURN Control(s,dispatch,plan.stages[i],0,quit)
		END
	END;
	#IF KERNEL_WIDE_SHELL THEN
	IF ~plan.background & (plan.count = 1) & Retained(s,plan.stages[0],status) THEN
		IF direct THEN RETURN status END;
		RETURN status MOD 256 (* match a foreground child's exit status *)
	END;
	#END
	IF direct & ~plan.background & (plan.count = 1) THEN RETURN Pipeline.Invoke(dispatch,plan.stages[0],s.modules) END;
	IF plan.background THEN RETURN Jobs.Start(s.jobs,dispatch,plan,s.modules) END;
	RETURN Pipeline.Run(dispatch,plan,s.modules)
END Execute;

PROCEDURE Finish*(VAR s: Session; status: SIGNED64): SIGNED64;
VAR code: SIGNED64;
BEGIN
	code := Jobs.Wait(s.jobs);
	#IF KERNEL_WIDE_SHELL THEN
	IF ~Loader.CloseSession(s.modules) THEN
		IO.ErrorLine("kernelcli: cannot close retained modules"); IF code = 0 THEN code := 1 END
	END;
	#END
	IF status # 0 THEN RETURN status ELSE RETURN code END
END Finish;

END KernelShellSession.
