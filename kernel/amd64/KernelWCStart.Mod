MODULE KernelWCStart;
(* SPDX-License-Identifier: GPL-3.0-only *)
IMPORT Args := KernelArguments, KernelWC, Sys := LinuxAMD64Syscalls;

PROCEDURE Main(): SIGNED64;
VAR args: Args.List;
BEGIN Args.Slice(1, args); RETURN KernelWC.Run(args) END Main;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Main()) END Start;
END KernelWCStart.
