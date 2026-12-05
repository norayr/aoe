MODULE HeapArrayStart;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, HeapArrayProbe, Sys := LinuxAMD64Syscalls;

PROCEDURE Main(): SIGNED32;
VAR args: Args.List;
BEGIN Args.Slice(1,args); RETURN HeapArrayProbe.Check(args) END Main;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Main()) END Start;

END HeapArrayStart.
