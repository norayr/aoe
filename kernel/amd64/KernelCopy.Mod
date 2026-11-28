MODULE KernelCopy;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelStreamCopy, KernelInstances, Sys := LinuxAMD64Syscalls;

PROCEDURE Run(): SIGNED64;
VAR worker: KernelStreamCopy.Worker;
BEGIN
	NEW(worker, 0, 1);
	IF worker = NIL THEN RETURN 1 END;
	IF KernelInstances.Join(worker) # 0 THEN RETURN 1 END;
	IF worker.result # 0 THEN RETURN 1 END;
	RETURN 0
END Run;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Run()) END Start;

END KernelCopy.
