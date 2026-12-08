MODULE KernelCC;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT Args := KernelArguments, KernelCompileCommand, KernelObjectPaths, Sys := LinuxAMD64Syscalls;

VAR args: Args.List;

BEGIN KernelObjectPaths.Init; Args.Slice(1,args); Sys.ExitThread(KernelCompileCommand.Run(args)) END KernelCC.
