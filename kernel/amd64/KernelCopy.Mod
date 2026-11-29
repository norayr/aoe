MODULE KernelCopy;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT SYSTEM, Args := KernelArguments, KernelStreamCopy, KernelInstances, Sys := LinuxAMD64Syscalls;

PROCEDURE ErrorLine(CONST message: ARRAY OF CHAR);
VAR ignored: SIGNED64; lf: CHAR;
BEGIN
	ignored := Sys.Call3(1, 2, ADDRESS OF message[0], LEN(message)-1);
	lf := 0AX; ignored := Sys.Call3(1, 2, ADDRESS OF lf, 1)
END ErrorLine;

PROCEDURE StdinOperand(name: ADDRESS): BOOLEAN;
VAR ch: CHAR;
BEGIN
	SYSTEM.GET(name, ch); IF ch # '-' THEN RETURN FALSE END;
	SYSTEM.GET(name+1, ch); RETURN ch = 0X
END StdinOperand;

PROCEDURE Run(): SIGNED64;
VAR worker: KernelStreamCopy.Worker; name: ADDRESS; fd, res: SIGNED64; owned: BOOLEAN;
BEGIN
	IF Args.count > 2 THEN ErrorLine("usage: kernelcopy [file|-]"); RETURN 2 END;
	name := Args.At(1); fd := 0; owned := (name # 0) & ~StdinOperand(name);
	IF owned THEN
		REPEAT fd := Sys.Call6(257, -100, name, 0, 0, 0, 0) UNTIL fd # -4; (* openat, read-only *)
		IF fd < 0 THEN ErrorLine("kernelcopy: cannot open input"); RETURN 1 END
	END;
	NEW(worker, SIGNED32(fd), 1);
	IF worker = NIL THEN res := -12
	ELSE
		res := KernelInstances.Join(worker);
		IF res = 0 THEN res := worker.result END
	END;
	IF owned THEN IF Sys.Call3(3, fd, 0, 0) # 0 THEN ErrorLine("kernelcopy: cannot close input"); RETURN 1 END END;
	IF res # 0 THEN ErrorLine("kernelcopy: copy failed"); RETURN 1 END;
	RETURN 0
END Run;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Run()) END Start;

END KernelCopy.
