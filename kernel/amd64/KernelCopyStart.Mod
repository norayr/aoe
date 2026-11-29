MODULE KernelCopyStart;
(* SPDX-License-Identifier: GPL-3.0-only *)
IMPORT Args := KernelArguments, KernelCopy, Sys := LinuxAMD64Syscalls;

PROCEDURE Main(): SIGNED64;
VAR args: Args.List;
BEGIN Args.Slice(1, args); RETURN KernelCopy.Run(args) END Main;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED} Sys.ExitThread(Main()) END Start;
END KernelCopyStart.
