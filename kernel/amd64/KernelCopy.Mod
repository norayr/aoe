MODULE KernelCopy;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, KernelIO, KernelStreamCopy, KernelInstances, Sys := LinuxAMD64Syscalls;

PROCEDURE Run*(CONST args: Args.List): SIGNED64;
VAR worker: KernelStreamCopy.Worker; name: ADDRESS; fd, res: SIGNED64; owned: BOOLEAN;
BEGIN
	IF args.count > 1 THEN KernelIO.ErrorLine("usage: kernelcopy [file|-]"); RETURN 2 END;
	name := Args.Item(args, 0); fd := 0; owned := (name # 0) & ~Args.Matches(name, "-");
	IF owned THEN
		REPEAT fd := Sys.Call6(257, -100, name, 0, 0, 0, 0) UNTIL fd # -4; (* openat, read-only *)
		IF fd < 0 THEN KernelIO.ErrorLine("kernelcopy: cannot open input"); RETURN 1 END
	END;
	NEW(worker, SIGNED32(fd), 1);
	IF worker = NIL THEN res := -12
	ELSE
		res := KernelInstances.Join(worker);
		IF res = 0 THEN res := worker.result END
	END;
	IF owned THEN IF Sys.Call3(3, fd, 0, 0) # 0 THEN KernelIO.ErrorLine("kernelcopy: cannot close input"); RETURN 1 END END;
	IF res # 0 THEN KernelIO.ErrorLine("kernelcopy: copy failed"); RETURN 1 END;
	RETURN 0
END Run;

END KernelCopy.
