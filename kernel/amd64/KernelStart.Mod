MODULE KernelStart;
(* SPDX-License-Identifier: GPL-3.0-only *)

IMPORT KernelMain, Sys := LinuxAMD64Syscalls;

PROCEDURE {OPENING} Start;
BEGIN {UNCOOPERATIVE, UNCHECKED}
	Sys.ExitThread(KernelMain.Run());
END Start;

END KernelStart.
