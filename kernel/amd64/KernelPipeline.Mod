MODULE KernelPipeline;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, Cmd := KernelCommandLine, R := KernelRedirection, IO := KernelIO, Sys := LinuxAMD64Syscalls;

TYPE Dispatch* = PROCEDURE(name: ADDRESS; CONST args: Args.List): SIGNED64;
	Pipe = ARRAY 2 OF SIGNED32;
	Links = ARRAY Cmd.MaxStages-1 OF Pipe;

PROCEDURE Duplicate(fd,destination: SIGNED32): BOOLEAN;
VAR res: SIGNED64;
BEGIN REPEAT res := Sys.Call3(33,fd,destination,0) UNTIL res # -4; RETURN res = destination END Duplicate;

PROCEDURE Close(fd: SIGNED32);
VAR ignored: SIGNED64;
BEGIN ignored := Sys.Call3(3,fd,0,0) END Close;

PROCEDURE Open(VAR link: Pipe): BOOLEAN;
VAR i: SIGNED32; res: SIGNED64;
BEGIN
	REPEAT res := Sys.Call3(293,ADDRESS OF link[0],0,0) UNTIL res # -4; (* pipe2 *)
	IF res # 0 THEN RETURN FALSE END;
	(* Keep original pipe ends separate from stdin/stdout/stderr, even if a
	   caller closed one. Children can then wire fd 0/1 before closing links. *)
	FOR i := 0 TO 1 DO
		IF link[i] < 3 THEN
			REPEAT res := Sys.Call3(72,link[i],0,3) UNTIL res # -4; (* fcntl F_DUPFD *)
			IF res < 0 THEN Close(link[0]); Close(link[1]); RETURN FALSE END;
			Close(link[i]); link[i] := SIGNED32(res)
		END
	END;
	RETURN TRUE
END Open;

PROCEDURE CloseLinks(CONST links: Links; count: SIGNED32);
VAR i: SIGNED32;
BEGIN FOR i := 0 TO count-1 DO Close(links[i,0]); Close(links[i,1]) END END CloseLinks;

PROCEDURE Invoke*(dispatch: Dispatch; CONST stage: Cmd.Stage): SIGNED64;
BEGIN
	IF ~R.Apply(stage.files) THEN RETURN 1 END;
	RETURN dispatch(stage.name,stage.args)
END Invoke;

PROCEDURE Run*(dispatch: Dispatch; CONST line: Cmd.Storage): SIGNED64;
VAR links: Links; children: ARRAY Cmd.MaxStages OF SIGNED64;
	opened,started,i,status: SIGNED32; pid,res,result,code: SIGNED64; wired: BOOLEAN;
BEGIN
	opened := 0;
	WHILE opened < line.count-1 DO
		IF ~Open(links[opened]) THEN CloseLinks(links,opened); IO.ErrorLine("kernelcli: cannot open pipeline"); RETURN 1 END;
		INC(opened)
	END;
	started := 0;
	LOOP
		IF started = line.count THEN EXIT END;
		pid := Sys.Call3(57,0,0,0); (* fork; no exec *)
		IF pid = 0 THEN
			wired := TRUE;
			IF started > 0 THEN wired := Duplicate(links[started-1,0],0) END;
			IF started < opened THEN wired := wired & Duplicate(links[started,1],1) END;
			CloseLinks(links,opened);
			IF ~wired THEN IO.ErrorLine("kernelcli: cannot connect pipeline stage"); Sys.ExitThread(1) END;
			Sys.ExitThread(Invoke(dispatch,line.stages[started]))
		END;
		IF pid < 0 THEN EXIT END;
		children[started] := pid; INC(started)
	END;
	CloseLinks(links,opened);
	result := 0;
	IF started # line.count THEN
		IO.ErrorLine("kernelcli: fork failed"); result := 1;
		FOR i := 0 TO started-1 DO res := Sys.Call3(62,children[i],9,0) END
	END;
	(* Wait only once every worker is running and the parent holds no pipe
	   ends. Like hosted ShellCommands, report the leftmost failed stage. *)
	FOR i := 0 TO started-1 DO
		REPEAT res := Sys.Call6(61,children[i],ADDRESS OF status,0,0,0,0) UNTIL res # -4;
		IF res # children[i] THEN code := 1
		ELSIF status MOD 128 # 0 THEN code := 128+status MOD 128
		ELSE code := status DIV 256 MOD 256 END;
		IF result = 0 THEN result := code END
	END;
	RETURN result
END Run;

END KernelPipeline.
