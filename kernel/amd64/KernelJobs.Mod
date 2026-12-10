MODULE KernelJobs;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Cmd := KernelCommandLine, Pipeline := KernelPipeline, IO := KernelIO, Sys := LinuxAMD64Syscalls, Loader := KernelSymbolCheck;

TYPE Session* = RECORD jobs: ARRAY 64 OF Pipeline.Job; count: SIGNED32 END;
	PollFD = RECORD fd: SIGNED32; events, returned: SIGNED16 END;

PROCEDURE Init*(VAR session: Session);
BEGIN session.count := 0 END Init;

PROCEDURE Start*(VAR session: Session; dispatch: Pipeline.Dispatch; CONST line: Cmd.Storage; CONST modules: Loader.Session): SIGNED64;
BEGIN
	IF session.count = LEN(session.jobs) THEN IO.ErrorLine("kernelcli: too many background jobs; use wait"); RETURN 1 END;
	IF ~Pipeline.Start(dispatch,line,modules,session.jobs[session.count]) THEN RETURN 1 END;
	INC(session.count); RETURN 0
END Start;

PROCEDURE Wait*(VAR session: Session): SIGNED64;
VAR i: SIGNED32; result, code: SIGNED64;
BEGIN
	result := 0;
	FOR i := 0 TO session.count-1 DO
		code := Pipeline.Wait(session.jobs[i]); IF result = 0 THEN result := code END
	END;
	session.count := 0; RETURN result
END Wait;

PROCEDURE Plain*(CONST stage: Cmd.Stage): BOOLEAN;
BEGIN RETURN (stage.args.count = 0) & (stage.files.input = 0) & (stage.files.output = 0) END Plain;

PROCEDURE WaitCommand*(VAR session: Session; CONST stage: Cmd.Stage): SIGNED64;
BEGIN
	IF ~Plain(stage) THEN IO.ErrorLine("kernelcli: wait takes no operands or redirections"); RETURN 2 END;
	RETURN Wait(session)
END WaitCommand;

(* While awaiting input, collect exited children and retain their status.
   Poll only while workers remain; otherwise the usual read can block. *)
PROCEDURE Ready*(VAR session: Session): BOOLEAN;
VAR fd: PollFD; i: SIGNED32; running: BOOLEAN; res: SIGNED64;
BEGIN
	fd.fd := 0; fd.events := 1; (* POLLIN; hangup and errors also wake poll. *)
	LOOP
		running := FALSE;
		FOR i := 0 TO session.count-1 DO IF ~Pipeline.Collect(session.jobs[i],FALSE) THEN running := TRUE END END;
		IF ~running THEN RETURN TRUE END;
		res := Sys.Call3(7,ADDRESS OF fd,1,100);
		IF res > 0 THEN RETURN TRUE ELSIF (res < 0) & (res # -4) THEN RETURN FALSE END
	END
END Ready;

END KernelJobs.
