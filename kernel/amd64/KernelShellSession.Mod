MODULE KernelShellSession;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, Cmd := KernelCommandLine, Aliases := KernelAliases,
	Pipeline := KernelPipeline, Jobs := KernelJobs, IO := KernelIO, Sys := LinuxAMD64Syscalls;

CONST MaxDepth = 16;
TYPE Session* = RECORD aliases-: Aliases.Table; jobs*: Jobs.Session; depth: SIGNED32 END;

PROCEDURE Init*(VAR s: Session);
BEGIN s.aliases := NIL; s.depth := 0; Jobs.Init(s.jobs) END Init;

(* Scripts have their own descriptors and never consume the command's stdin.
   A buffer may read ahead because it belongs to this script frame alone. *)
PROCEDURE Source(VAR s: Session; dispatch: Pipeline.Dispatch; path: ADDRESS): SIGNED64;
VAR fd, n, result, closed: SIGNED64; buffer,line: ARRAY 4096 OF CHAR;
	pos, used, len: SIGNED32; ch: CHAR; quit: BOOLEAN;
BEGIN
	IF s.depth = MaxDepth THEN IO.ErrorLine("kernelcli: script nesting limit exceeded"); RETURN 2 END;
	REPEAT fd := Sys.Call6(257,-100,path,0,0,0,0) UNTIL fd # -4;
	IF fd < 0 THEN IO.ErrorLine("kernelcli: cannot open script"); RETURN 1 END;
	IF fd < 3 THEN
		REPEAT n := Sys.Call3(72,fd,0,3) UNTIL n # -4; (* F_DUPFD *)
		closed := Sys.Call3(3,fd,0,0); fd := n;
		IF fd < 0 THEN IO.ErrorLine("kernelcli: cannot move script descriptor"); RETURN 1 END
	END;
	INC(s.depth); pos := 0; used := 0; len := 0; result := 0; quit := FALSE;
	LOOP
		IF pos = used THEN
			n := IO.Read(SIGNED32(fd),buffer);
			IF n < 0 THEN IO.ErrorLine("kernelcli: cannot read script"); result := 1; EXIT END;
			IF n = 0 THEN
				IF len > 0 THEN line[len] := 0X; result := Execute(s,dispatch,ADDRESS OF line[0],FALSE,quit) END;
				EXIT
			END;
			pos := 0; used := SIGNED32(n)
		END;
		ch := buffer[pos]; INC(pos);
		IF (ch = 0AX) OR (ch = 0DX) THEN
			line[len] := 0X; result := Execute(s,dispatch,ADDRESS OF line[0],FALSE,quit); len := 0;
			IF (result # 0) OR quit THEN EXIT END
		ELSIF (len = LEN(line)-1) OR (ch = 0X) THEN IO.ErrorLine("kernelcli: invalid or overlong script line"); result := 2; EXIT
		ELSE line[len] := ch; INC(len) END
	END;
	DEC(s.depth); closed := Sys.Call3(3,fd,0,0);
	IF (closed # 0) & (result = 0) THEN RETURN 1 END;
	RETURN result
END Source;

PROCEDURE SourceCommand*(VAR s: Session; dispatch: Pipeline.Dispatch; CONST args: Args.List): SIGNED64;
VAR path: ADDRESS;
BEGIN
	path := Args.Item(args,0);
	IF (args.count # 1) OR Args.Matches(path,"") THEN IO.ErrorLine("kernelcli: expected one script filename"); RETURN 2 END;
	RETURN Source(s,dispatch,path)
END SourceCommand;

PROCEDURE Execute*(VAR s: Session; dispatch: Pipeline.Dispatch; line: ADDRESS; direct: BOOLEAN; VAR quit: BOOLEAN): SIGNED64;
VAR plan: Cmd.Storage; words: Aliases.Words; name, start: ADDRESS; i: SIGNED64; ch: CHAR;
BEGIN
	quit := FALSE;
	start := line; SYSTEM.GET(line,ch); WHILE (ch = ' ') OR (ch = 09X) DO INC(line); SYSTEM.GET(line,ch) END;
	IF ch = '#' THEN RETURN 0 END;
	IF ch = 0X THEN
		IF direct THEN IO.ErrorLine("kernelcli: expected a command"); RETURN 2 ELSE RETURN 0 END
	END;
	IF ~Cmd.Parse(start,plan) THEN RETURN 2 END;
	name := plan.stages[0].name;
	IF Cmd.IsExit(name) THEN
		IF Jobs.Plain(plan.stages[0]) THEN quit := TRUE; RETURN 0 END;
		IO.ErrorLine("kernelcli: exit takes no operands or redirections"); RETURN 2
	ELSIF Cmd.IsWait(name) THEN RETURN Jobs.WaitCommand(s.jobs,plan.stages[0])
	ELSIF Cmd.Stateful(name) THEN
		IF (plan.stages[0].files.input # 0) OR (plan.stages[0].files.output # 0) THEN
			IO.ErrorLine("kernelcli: session commands do not take redirections"); RETURN 2
		END;
		IF Cmd.IsSource(name) THEN RETURN SourceCommand(s,dispatch,plan.stages[0].args)
		ELSIF Args.Matches(name,"alias") THEN
			IF s.aliases = NIL THEN NEW(s.aliases); IF s.aliases = NIL THEN RETURN 1 END END;
			RETURN s.aliases.Define(line)
		ELSE
			IF plan.stages[0].args.count = 0 THEN IO.ErrorLine("kernelcli: expected an alias name"); RETURN 2 END;
			IF s.aliases # NIL THEN FOR i := 0 TO plan.stages[0].args.count-1 DO s.aliases.Remove(Args.Item(plan.stages[0].args,i)) END END;
			RETURN 0
		END
	END;
	IF (s.aliases # NIL) & ~s.aliases.Expand(plan,words) THEN RETURN 2 END;
	IF direct & ~plan.background & (plan.count = 1) THEN RETURN Pipeline.Invoke(dispatch,plan.stages[0]) END;
	IF plan.background THEN RETURN Jobs.Start(s.jobs,dispatch,plan) END;
	RETURN Pipeline.Run(dispatch,plan)
END Execute;

PROCEDURE Finish*(VAR s: Session; status: SIGNED64): SIGNED64;
VAR code: SIGNED64;
BEGIN code := Jobs.Wait(s.jobs); IF status # 0 THEN RETURN status ELSE RETURN code END END Finish;

END KernelShellSession.
