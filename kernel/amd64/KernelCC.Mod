MODULE KernelCC;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, KernelCompileCommand, Sys := LinuxAMD64Syscalls;

VAR args: Args.List;

BEGIN Args.Slice(1,args); Sys.ExitThread(KernelCompileCommand.Run(args)) END KernelCC.
