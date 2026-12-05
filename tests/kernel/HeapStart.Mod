MODULE HeapStart;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, HeapArrayProbe, HeapRecordProbe, Sys := LinuxAMD64Syscalls;

PROCEDURE Main(): SIGNED32;
VAR args: Args.List; result: SIGNED32;
BEGIN
	Args.Slice(1,args);
	result := HeapArrayProbe.Check(args); IF result # 0 THEN RETURN result END;
	result := HeapRecordProbe.Check(args); IF result # 0 THEN RETURN 16+result END;
	RETURN 0
END Main;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Main()) END Start;

END HeapStart.
