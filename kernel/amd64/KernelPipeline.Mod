MODULE KernelPipeline;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Cmd := KernelCommandLine, R := KernelRedirection, IO := KernelIO, Sys := LinuxAMD64Syscalls, Loader := KernelSymbolCheck;

TYPE Dispatch* = PROCEDURE(CONST stage: Cmd.Stage; CONST modules: Loader.Session): SIGNED64;
	Pipe = ARRAY 2 OF SIGNED32;
	Links = ARRAY Cmd.MaxStages-1 OF Pipe;
	Worker = RECORD pid, code: SIGNED64 END;
	Job* = RECORD workers: ARRAY Cmd.MaxStages OF Worker; count: SIGNED32 END;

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

PROCEDURE EmptyInput(): BOOLEAN;
VAR link: Pipe; ok: BOOLEAN;
BEGIN
	IF ~Open(link) THEN RETURN FALSE END;
	Close(link[1]); ok := Duplicate(link[0],0); Close(link[0]); RETURN ok
END EmptyInput;

PROCEDURE CloseLinks(CONST links: Links; count: SIGNED32);
VAR i: SIGNED32;
BEGIN FOR i := 0 TO count-1 DO Close(links[i,0]); Close(links[i,1]) END END CloseLinks;

PROCEDURE Invoke*(dispatch: Dispatch; CONST stage: Cmd.Stage; CONST modules: Loader.Session): SIGNED64;
BEGIN
	IF ~R.Apply(stage.files) THEN RETURN 1 END;
	RETURN dispatch(stage,modules)
END Invoke;

(* Collect any finished workers without losing the leftmost failure order.
   An unreaped worker is still identified by its original pid. *)
PROCEDURE Collect*(VAR job: Job; block: BOOLEAN): BOOLEAN;
VAR i, status, flags: SIGNED32; res: SIGNED64; done: BOOLEAN;
BEGIN
	flags := 1; IF block THEN flags := 0 END; done := TRUE;
	FOR i := 0 TO job.count-1 DO
		IF job.workers[i].pid # 0 THEN
			REPEAT res := Sys.Call6(61,job.workers[i].pid,ADDRESS OF status,flags,0,0,0) UNTIL res # -4;
			IF res = 0 THEN done := FALSE
			ELSE
				IF res # job.workers[i].pid THEN job.workers[i].code := 1
				ELSIF status MOD 128 # 0 THEN job.workers[i].code := 128+status MOD 128
				ELSE job.workers[i].code := status DIV 256 MOD 256 END;
				job.workers[i].pid := 0
			END
		END
	END;
	RETURN done
END Collect;

PROCEDURE Wait*(VAR job: Job): SIGNED64;
VAR i: SIGNED32;
BEGIN
	IF ~Collect(job,TRUE) THEN RETURN 1 END;
	FOR i := 0 TO job.count-1 DO IF job.workers[i].code # 0 THEN RETURN job.workers[i].code END END;
	RETURN 0
END Wait;

PROCEDURE Start*(dispatch: Dispatch; CONST line: Cmd.Storage; CONST modules: Loader.Session; VAR job: Job): BOOLEAN;
VAR links: Links; opened,started,i: SIGNED32; pid,ignored: SIGNED64; wired,done: BOOLEAN;
BEGIN
	job.count := 0;
	opened := 0;
	WHILE opened < line.count-1 DO
		IF ~Open(links[opened]) THEN CloseLinks(links,opened); IO.ErrorLine("kernelcli: cannot open pipeline"); RETURN FALSE END;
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
			IF (started = 0) & line.background & (line.stages[0].files.input = 0) THEN wired := wired & EmptyInput() END;
			IF ~wired THEN IO.ErrorLine("kernelcli: cannot connect pipeline stage"); Sys.ExitThread(1) END;
			(* Inspection sees the fork-time registry; ordinary module calls
			   still go through the one-shot dispatcher. *)
			Sys.ExitThread(Invoke(dispatch,line.stages[started],modules))
		END;
		IF pid < 0 THEN EXIT END;
		job.workers[started].pid := pid; job.workers[started].code := 0; INC(started)
	END;
	CloseLinks(links,opened);
	job.count := started;
	IF started # line.count THEN
		IO.ErrorLine("kernelcli: fork failed");
		FOR i := 0 TO started-1 DO ignored := Sys.Call3(62,job.workers[i].pid,9,0) END;
		done := Collect(job,TRUE); RETURN FALSE
	END;
	RETURN TRUE
END Start;

PROCEDURE Run*(dispatch: Dispatch; CONST line: Cmd.Storage; CONST modules: Loader.Session): SIGNED64;
VAR job: Job;
BEGIN
	IF ~Start(dispatch,line,modules,job) THEN RETURN 1 END;
	RETURN Wait(job)
END Run;

END KernelPipeline.
